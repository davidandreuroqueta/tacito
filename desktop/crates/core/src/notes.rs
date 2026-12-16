use crate::l10n::Phrase;
use crate::marks::{ParagraphMarks, has_content};
use crate::{files, meeting_files};
use chrono::{DateTime, FixedOffset, Local};
use std::collections::BTreeSet;
use std::fs;
use std::io::ErrorKind;
use std::path::{Path, PathBuf};

const JOIN_WINDOW_S: f64 = 15.0 * 60.0;

#[derive(Debug, PartialEq, Eq)]
pub enum Cleanup {
    DeleteFolder,
    RemoveMedia(Vec<&'static str>),
    LeaveAlone,
}

pub fn cleanup(present: &[String], has_notes: bool) -> Cleanup {
    let mut own = meeting_files::own_recording_files();
    own.extend(meeting_files::own_note_files());
    if !only_holds(present, &own) {
        return Cleanup::LeaveAlone;
    }
    if !has_notes {
        return Cleanup::DeleteFolder;
    }
    let media = meeting_files::own_media();
    Cleanup::RemoveMedia(media.into_iter().filter(|name| present.iter().any(|file| file == name)).collect())
}

fn only_holds(present: &[String], known: &BTreeSet<&'static str>) -> bool {
    present
        .iter()
        .filter(|name| !meeting_files::is_own_temporary(name))
        .all(|name| known.contains(name.as_str()))
}

pub fn is_empty_note(folder: &Path) -> bool {
    let present = files::names_in(folder);
    let mut note_files = meeting_files::own_note_files();
    note_files.insert(meeting_files::META);
    if !only_holds(&present, &note_files) {
        return false;
    }
    let text = match fs::read_to_string(meeting_files::path(meeting_files::NOTES_MARKDOWN, folder)) {
        Ok(text) => text,
        Err(error) if error.kind() == ErrorKind::NotFound => String::new(),
        Err(_) => return false,
    };
    let screenshots = files::names_in(&meeting_files::path(meeting_files::SCREENSHOTS, folder));
    !has_content(&text) && screenshots.iter().all(|name| name.starts_with('.'))
}

pub fn next_screenshot(existing: &[String]) -> String {
    let used = existing.iter().filter_map(|name| {
        let stem = Path::new(name).file_stem()?.to_str()?;
        (stem.len() == 3).then(|| stem.parse::<u32>().ok()).flatten()
    });
    format!("{:03}.png", used.max().unwrap_or_default() + 1)
}

pub struct NotesStore {
    pub folder: PathBuf,
    pub start: DateTime<FixedOffset>,
    pub text: String,
    pub changed: bool,
    pub read_only: bool,
    marks: ParagraphMarks,
    unsaved: bool,
}

impl NotesStore {
    pub fn open(folder: &Path, start: DateTime<FixedOffset>) -> NotesStore {
        let path = meeting_files::path(meeting_files::NOTES_MARKDOWN, folder);
        let contents = fs::read_to_string(&path);
        let read_only = contents.as_ref().is_err_and(|error| error.kind() != ErrorKind::NotFound);
        let text = contents.unwrap_or_default();
        let json = fs::read(meeting_files::path(meeting_files::NOTES, folder)).ok();
        let marks = ParagraphMarks::load(&text, json.as_deref(), seconds_since(start));
        NotesStore {
            folder: folder.to_path_buf(),
            start,
            text,
            changed: false,
            read_only,
            marks,
            unsaved: false,
        }
    }

    pub fn has_content(&self) -> bool {
        self.read_only || has_content(&self.text)
    }

    pub fn times(&self) -> &[f64] {
        self.marks.times()
    }

    pub fn edit(&mut self, text: &str) {
        if self.read_only || text == self.text {
            return;
        }
        text.clone_into(&mut self.text);
        self.marks.update(text, seconds_since(self.start).max(0.0));
        self.changed = true;
        self.unsaved = true;
    }

    pub fn append(&mut self, addition: &str) -> bool {
        if self.read_only || addition.is_empty() {
            return false;
        }
        let text = format!("{}{addition}", self.text);
        self.edit(&text);
        true
    }

    pub fn has_unsaved_text(&self) -> bool {
        self.unsaved
    }

    pub fn save(&mut self) -> Result<(), Phrase> {
        if !self.unsaved {
            return Ok(());
        }
        let markdown = meeting_files::path(meeting_files::NOTES_MARKDOWN, &self.folder);
        let json = meeting_files::path(meeting_files::NOTES, &self.folder);
        files::write_atomic(&markdown, self.text.as_bytes())
            .and_then(|()| files::write_atomic(&json, &self.marks.json()))
            .map_err(|error| Phrase::verbatim(error.to_string()))?;
        self.unsaved = false;
        Ok(())
    }

    pub fn save_screenshot(&self, png: &[u8]) -> Result<String, Phrase> {
        let folder = meeting_files::path(meeting_files::SCREENSHOTS, &self.folder);
        let failed = |error: std::io::Error| Phrase::verbatim(error.to_string());
        fs::create_dir_all(&folder).map_err(failed)?;
        let name = next_screenshot(&files::names_in(&folder));
        files::write_atomic(&folder.join(&name), png).map_err(failed)?;
        Ok(format!("{}/{name}", files::name_of(&folder)))
    }

    pub fn joins_recording(&self, recording_start: DateTime<FixedOffset>) -> bool {
        self.has_content() && (recording_start - self.start).as_seconds_f64() < JOIN_WINDOW_S
    }

    pub fn move_to(
        &mut self,
        destination: &Path,
        start: DateTime<FixedOffset>,
    ) -> Result<NotesStore, Phrase> {
        self.save()?;
        for name in [meeting_files::NOTES_MARKDOWN, meeting_files::NOTES, meeting_files::SCREENSHOTS] {
            let source = meeting_files::path(name, &self.folder);
            if !source.exists() || meeting_files::path(name, destination).exists() {
                continue;
            }
            fs::rename(&source, destination.join(files::name_of(&source)))
                .map_err(|error| Phrase::verbatim(error.to_string()))?;
        }
        let mut shifted = ParagraphMarks::load(&self.text, Some(&self.marks.json()), 0.0);
        shifted.shift((start - self.start).as_seconds_f64());
        let json = meeting_files::path(meeting_files::NOTES, destination);
        files::write_atomic(&json, &shifted.json()).map_err(|error| Phrase::verbatim(error.to_string()))?;
        Ok(NotesStore::open(destination, start))
    }
}

fn seconds_since(start: DateTime<FixedOffset>) -> f64 {
    (Local::now().fixed_offset() - start).as_seconds_f64()
}

#[cfg(test)]
mod tests {
    use super::{Cleanup, NotesStore, cleanup, is_empty_note, next_screenshot};
    use chrono::{Local, TimeDelta};
    use std::fs;

    fn names(list: &[&str]) -> Vec<String> {
        list.iter().map(|name| (*name).to_owned()).collect()
    }

    #[test]
    fn a_discarded_recording_only_loses_the_files_of_the_app() {
        let recording = ["meta.json", "me.wav", "others.wav", ".meeting.lock"];
        assert_eq!(cleanup(&names(&recording), false), Cleanup::DeleteFolder);
        let with_notes = names(&["meta.json", "me.wav", "notes.md", "live"]);
        assert_eq!(cleanup(&with_notes, true), Cleanup::RemoveMedia(vec!["me.wav", "live"]));
        assert_eq!(cleanup(&names(&["meta.json", "contract.pdf"]), false), Cleanup::LeaveAlone);
    }

    #[test]
    fn screenshots_are_numbered_after_the_last_one() {
        assert_eq!(next_screenshot(&[]), "001.png");
        assert_eq!(next_screenshot(&names(&["001.png", "007.jpg", "auto-12.png"])), "008.png");
    }

    #[test]
    fn a_note_is_saved_with_its_moments() {
        let folder = tempfile::tempdir().unwrap();
        let start = Local::now().fixed_offset() - TimeDelta::seconds(30);
        let mut store = NotesStore::open(folder.path(), start);
        assert!(!store.has_content() && store.save().is_ok());
        store.edit("Call Alice");
        assert!(store.has_unsaved_text() && store.append("\nBob"));
        store.save().unwrap();
        let reopened = NotesStore::open(folder.path(), start);
        assert_eq!(reopened.text, "Call Alice\nBob");
        assert!((29.0..40.0).contains(&reopened.times()[0]));
    }

    #[test]
    fn a_file_that_is_not_text_is_left_alone() {
        let folder = tempfile::tempdir().unwrap();
        fs::write(folder.path().join("notes.md"), [0xFF, 0xFE, 0x00]).unwrap();
        let mut store = NotesStore::open(folder.path(), Local::now().fixed_offset());
        store.edit("x");
        assert!(store.read_only && store.has_content() && !store.append("y") && !store.has_unsaved_text());
        assert!(!is_empty_note(folder.path()));
    }

    #[test]
    fn a_loose_note_moves_to_the_recording() {
        let root = tempfile::tempdir().unwrap();
        let (note, recording) = (root.path().join("note"), root.path().join("recording"));
        fs::create_dir_all(&note).unwrap();
        fs::create_dir_all(&recording).unwrap();
        let start = Local::now().fixed_offset() - TimeDelta::seconds(120);
        let mut store = NotesStore::open(&note, start);
        store.edit("Agenda");
        assert_eq!(store.save_screenshot(b"png").unwrap(), "screenshots/001.png");
        let recording_start = start + TimeDelta::seconds(60);
        assert!(store.joins_recording(recording_start));
        let moved = store.move_to(&recording, recording_start).unwrap();
        assert_eq!(moved.text, "Agenda");
        assert!((59.0..70.0).contains(&moved.times()[0]));
        assert!(recording.join("screenshots").join("001.png").exists());
        assert!(is_empty_note(&note));
    }
}
