use crate::engine::{Engine, NOTES};
use base64::Engine as _;
use base64::engine::general_purpose::STANDARD;
use chrono::{DateTime, FixedOffset, Local};
use serde_json::{Value, json};
use std::fs;
use std::path::Path;
use std::time::{Duration, Instant};
use tacito_core::archive::{self, NewMeeting};
use tacito_core::commands;
use tacito_core::events::{self, Event};
use tacito_core::l10n::Phrase;
use tacito_core::meta::{self, MeetingKind};
use tacito_core::notes::{self, NotesStore};
use tacito_core::process::Cancellation;
use tacito_core::{files, log, phrase, text};

const SAVE_AFTER: Duration = Duration::from_secs(1);
const RETRY_AFTER: Duration = Duration::from_secs(10);

pub struct Notebook {
    pub store: NotesStore,
    pub title: String,
    pub recording: bool,
    pub loose: bool,
    pub save_at: Option<Instant>,
    visible: bool,
    generation: u64,
}

impl Notebook {
    pub fn json(&self, preparing_brief: bool) -> Value {
        json!({
            "preparing_brief": preparing_brief,
            "folder": self.store.folder,
            "title": self.title,
            "state": if self.recording { "recording" } else if self.loose { "loose" } else { "finished" },
            "start": self.store.start.to_rfc3339(),
            "read_only": self.store.read_only,
            "generation": self.generation,
        })
    }

    pub fn contents(&self) -> Value {
        json!({"text": self.store.text, "times": self.store.times(), "generation": self.generation})
    }
}

impl Engine {
    pub fn toggle_notes(&mut self) {
        if self.notebook.as_ref().is_some_and(|notebook| notebook.visible) {
            self.desktop.hide_window(NOTES);
            self.windows.remove(NOTES);
            self.hide_notebook();
        } else {
            self.show_notes();
        }
    }

    pub fn show_notes(&mut self) {
        let recording = self.active.as_ref().map(|active| (active.folder.clone(), active.title.clone()));
        match recording {
            Some((folder, title)) if !self.is_open(&folder) => {
                self.open_notebook(&folder, &title, true, false)
            }
            _ if self.notebook.is_none() => {
                self.new_note();
                return;
            }
            _ => {}
        }
        self.reveal_notes();
    }

    fn reveal_notes(&mut self) {
        if let Some(notebook) = &mut self.notebook {
            notebook.visible = true;
        }
        self.show(NOTES, json!({}));
    }

    fn is_open(&self, folder: &Path) -> bool {
        self.notebook.as_ref().is_some_and(|notebook| notebook.store.folder == folder)
    }

    pub fn new_note(&mut self) {
        if !self.can_leave_notes() {
            self.reveal_notes();
            return;
        }
        let now = Local::now();
        let event = self.candidates(None, None).into_iter().next();
        let title = event.as_ref().map_or_else(|| text!("Note %@", events::time(now)), |e| e.title.clone());
        let base = self.config.meetings_folder(&self.folders);
        let payload = event.as_ref().map(Event::json);
        let note = NewMeeting { title: &title, app: None, event: payload.as_ref(), kind: MeetingKind::Notes };
        match archive::create(&base, &note, now) {
            Ok(folder) => {
                log!("new note → {}", files::name_of(&folder));
                self.open_notebook(&folder, &title, false, true);
                self.reveal_notes();
            }
            Err(problem) => self.fail(&phrase!("I could not create the note: %@", &problem)),
        }
    }

    pub fn edit_notes(&mut self, folder: &Path) {
        if self.active.as_ref().is_some_and(|active| active.folder == folder) {
            self.show_notes();
            return;
        }
        let fields = archive::read(folder);
        let title = meta::text_of(&fields, "title").map_or_else(|| files::name_of(folder), str::to_owned);
        let loose = meta::text_of(&fields, "kind") == Some("notes");
        self.open_notebook(folder, &title, false, loose);
        self.reveal_notes();
    }

    pub fn open_notebook(&mut self, folder: &Path, title: &str, recording: bool, loose: bool) {
        if !self.is_open(folder) {
            if !self.can_leave_notes() {
                return;
            }
            self.close_notebook();
            let store = NotesStore::open(folder, start_of(folder));
            log!("notes: opening {}{}", files::name_of(folder), if loose { " (loose note)" } else { "" });
            self.place(store);
        }
        if let Some(notebook) = &mut self.notebook {
            title.clone_into(&mut notebook.title);
            notebook.recording = recording;
            notebook.loose = loose;
            notebook.visible |= recording;
        }
    }

    fn place(&mut self, store: NotesStore) {
        let (generation, visible) =
            self.notebook.as_ref().map_or((0, false), |notebook| (notebook.generation + 1, notebook.visible));
        let generation = generation.max(Local::now().timestamp_millis().unsigned_abs());
        self.edited_goals = None;
        self.notebook = Some(Notebook {
            store,
            title: String::new(),
            recording: false,
            loose: false,
            save_at: None,
            visible,
            generation,
        });
    }

    pub fn join_recording(&mut self, folder: &Path, title: &str) -> bool {
        let start = start_of(folder);
        let Some(notebook) =
            self.notebook.as_mut().filter(|notebook| notebook.loose && notebook.store.joins_recording(start))
        else {
            return false;
        };
        let old = notebook.store.folder.clone();
        match notebook.store.move_to(folder, start) {
            Ok(store) => {
                self.place(store);
                if let Some(notebook) = &mut self.notebook {
                    title.clone_into(&mut notebook.title);
                    notebook.recording = true;
                }
                log!("notes: loose note {} moves to the recording", files::name_of(&old));
                self.delete_empty_note(&old);
                true
            }
            Err(problem) => {
                log!("notes: could not move the note to the recording: {}", problem.english);
                false
            }
        }
    }

    pub fn recording_notes_finished(&mut self, folder: &Path, remains_as_note: bool) {
        if let Some(notebook) = self.notebook.as_mut().filter(|notebook| notebook.store.folder == folder) {
            notebook.recording = false;
            notebook.loose |= remains_as_note;
        }
    }

    pub fn forget_notebook(&mut self, folder: &Path) {
        if self.is_open(folder) {
            self.notebook = None;
            self.windows.remove(NOTES);
            self.desktop.hide_window(NOTES);
        }
    }

    pub fn write_notes(&mut self, generation: u64, text: &str) -> Value {
        let Some(notebook) = self.notebook.as_mut().filter(|notebook| notebook.generation == generation)
        else {
            return Value::Null;
        };
        notebook.store.edit(text);
        if notebook.store.has_unsaved_text() {
            notebook.save_at = Some(Instant::now() + SAVE_AFTER);
        }
        json!({"times": notebook.store.times()})
    }

    pub fn save_notes(&mut self) {
        let Some(notebook) = &mut self.notebook else { return };
        notebook.save_at = None;
        if let Err(problem) = notebook.store.save() {
            notebook.save_at = Some(Instant::now() + RETRY_AFTER);
            log!("notes: could not save: {}", problem.english);
            self.last_error = problem.text;
        }
    }

    fn can_leave_notes(&mut self) -> bool {
        self.save_notes();
        self.notebook
            .as_ref()
            .is_none_or(|notebook| !notebook.store.has_unsaved_text() || !notebook.store.folder.exists())
    }

    pub fn save_due_notes(&mut self, now: Instant) {
        let due = self.notebook.as_ref().and_then(|notebook| notebook.save_at).is_some_and(|at| at <= now);
        if due {
            self.save_notes();
        }
    }

    pub fn hide_notebook(&mut self) {
        self.save_notes();
        let Some(notebook) = &mut self.notebook else { return };
        notebook.visible = false;
        let changed = std::mem::take(&mut notebook.store.changed) && notebook.store.has_content();
        let folder = notebook.store.folder.clone();
        if changed {
            self.index_notes(&folder);
        }
    }

    pub fn close_notebook(&mut self) {
        self.save_notes();
        let Some(notebook) = self.notebook.take() else { return };
        let folder = notebook.store.folder.clone();
        if notebook.loose && !notebook.store.has_content() {
            self.delete_empty_note(&folder);
        } else if notebook.store.changed {
            self.index_notes(&folder);
        }
    }

    pub fn index_notes(&mut self, folder: &Path) {
        let recording = self.active.as_ref().is_some_and(|active| active.folder == folder);
        if recording || self.queue.contains(folder) || self.quitting.is_some() {
            return;
        }
        self.reindex(commands::notes_changed(&folder.display().to_string()));
    }

    fn reindex(&mut self, command: commands::Command) {
        if self.pipeline_problem().is_some() {
            return;
        }
        self.ask_pipeline(command, Cancellation::default(), |engine, done| {
            if let Err(problem) = done {
                engine.last_error = text!("I could not reindex the notes: %@", problem.text);
            }
            engine.refresh_recent();
        });
    }

    fn delete_empty_note(&mut self, folder: &Path) {
        let is_note = meta::text_of(&archive::read(folder), "kind") == Some("notes");
        if !is_note || !notes::is_empty_note(folder) {
            return;
        }
        match fs::remove_dir_all(folder) {
            Ok(()) => log!("empty note deleted: {}", files::name_of(folder)),
            Err(error) => log!("empty note not deleted: {error}"),
        }
        if self.quitting.is_none() {
            self.reindex(commands::index());
        }
    }

    pub fn save_screenshot(&mut self, encoded: &str) -> Result<Value, Phrase> {
        let bytes = STANDARD.decode(encoded).map_err(|error| Phrase::verbatim(error.to_string()))?;
        self.store_screenshot(&bytes)
    }

    fn store_screenshot(&mut self, bytes: &[u8]) -> Result<Value, Phrase> {
        let Some(notebook) = &self.notebook else { return Ok(Value::Null) };
        let path = notebook.store.save_screenshot(bytes)?;
        log!("notes: screenshot {path} ({} KB)", bytes.len() / 1024);
        Ok(json!({"path": path}))
    }

    pub fn region_captured(&mut self, image: Result<Vec<u8>, Phrase>) {
        let stored = image
            .and_then(|bytes| if bytes.is_empty() { Ok(Value::Null) } else { self.store_screenshot(&bytes) });
        match stored {
            Ok(Value::Null) => {}
            Ok(path) => {
                self.reveal_notes();
                self.tell("screenshot", path);
            }
            Err(problem) => {
                log!("notes: the screenshot failed: {}", problem.english);
                self.tell("screenshot", json!({"error": problem.text}));
            }
        }
    }
}

fn start_of(folder: &Path) -> DateTime<FixedOffset> {
    archive::start(folder).unwrap_or_else(|| Local::now().fixed_offset())
}
