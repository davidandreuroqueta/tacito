use crate::l10n::Phrase;
use crate::legacy::{self, Kind};
use crate::meta::{self, Fields, MeetingKind, Recording};
use crate::{brief, files, lock, meeting_files, names, phrase};
use chrono::{DateTime, FixedOffset, Local};
use serde_json::Value;
use std::fs;
use std::path::{Path, PathBuf};
use std::time::Duration;

pub struct NewMeeting<'a> {
    pub title: &'a str,
    pub app: Option<&'a str>,
    pub event: Option<&'a Value>,
    pub kind: MeetingKind,
}

pub fn create(base: &Path, meeting: &NewMeeting, now: DateTime<Local>) -> Result<PathBuf, Phrase> {
    let folder = free_folder(base, &names::folder(&now, meeting.title));
    files::create_private_folder(&folder).map_err(|error| Phrase::verbatim(error.to_string()))?;
    let fields = meta::initial(meeting.title, meeting.app, meeting.event, meeting.kind, &names::iso(&now));
    write(&fields, &folder)?;
    Ok(folder)
}

fn free_folder(base: &Path, name: &str) -> PathBuf {
    let numbered = (2..).map(|suffix| base.join(format!("{name}-{suffix}")));
    std::iter::once(base.join(name))
        .chain(numbered)
        .find(|path| !path.exists())
        .unwrap_or_else(|| base.join(name))
}

pub fn read(folder: &Path) -> Fields {
    let data = fs::read(folder.join(meeting_files::META)).unwrap_or_default();
    match legacy::read(Kind::Meta, &data) {
        Some(Value::Object(fields)) => fields,
        _ => Fields::new(),
    }
}

pub fn write(fields: &Fields, folder: &Path) -> Result<(), Phrase> {
    let mut fields = fields.clone();
    fields.entry("version").or_insert_with(|| legacy::META_VERSION.into());
    let data = serde_json::to_vec_pretty(&fields).unwrap_or_default();
    files::write_atomic(&folder.join(meeting_files::META), &data).map_err(|error| {
        phrase!("I could not save meta.json").followed_by(Phrase::verbatim(format!(" ({error})")))
    })
}

pub fn start(folder: &Path) -> Option<DateTime<FixedOffset>> {
    meta::text_of(&read(folder), "start").and_then(|start| DateTime::parse_from_rfc3339(start).ok())
}

pub fn update(folder: &Path, wait: Duration, change: impl FnOnce(Fields) -> Fields) -> Result<(), Phrase> {
    lock::holding(folder, wait, || write(&change(read(folder)), folder))
}

pub fn close(folder: &Path, recording: &Recording, wait: Duration) -> Result<(), Phrase> {
    let has_notes = meeting_files::path(meeting_files::NOTES_MARKDOWN, folder).exists();
    let recording = Recording { has_notes, ..recording.clone() };
    let end = names::iso(&Local::now());
    update(folder, wait, |fields| meta::closing(fields, &recording, &end))
}

pub fn convert_to_note(folder: &Path, duration: f64, wait: Duration) -> Result<(), Phrase> {
    let end = names::iso(&Local::now());
    update(folder, wait, |fields| meta::as_note(fields, duration, &end))
}

pub fn reassign(folder: &Path, title: &str, event: Option<&Value>, wait: Duration) -> Result<(), Phrase> {
    lock::holding(folder, wait, || {
        write(&meta::reassigned(read(folder), title, event), folder)?;
        rewrite_unlocked(meeting_files::BRIEF, folder, |data| data.map(|_| brief::cleared()))
    })
}

pub fn rewrite(
    name: &str,
    folder: &Path,
    wait: Duration,
    change: impl FnOnce(Option<Vec<u8>>) -> Option<Vec<u8>>,
) -> Result<(), Phrase> {
    lock::holding(folder, wait, || rewrite_unlocked(name, folder, change))
}

fn rewrite_unlocked(
    name: &str,
    folder: &Path,
    change: impl FnOnce(Option<Vec<u8>>) -> Option<Vec<u8>>,
) -> Result<(), Phrase> {
    let path = meeting_files::path(name, folder);
    match change(fs::read(&path).ok()) {
        Some(data) => files::write_atomic(&path, &data).map_err(|error| Phrase::verbatim(error.to_string())),
        None => Ok(()),
    }
}
