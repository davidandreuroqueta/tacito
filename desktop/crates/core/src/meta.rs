use crate::legacy::META_VERSION;
use crate::text;
use serde_json::{Map, Value, json};
use std::collections::BTreeMap;

pub type Fields = Map<String, Value>;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum MeetingKind {
    Meeting,
    Notes,
}

#[derive(Clone, Debug, Default, PartialEq)]
pub struct Recording {
    pub duration: f64,
    pub microphones: Vec<String>,
    pub sources: Vec<String>,
    pub incidents: Vec<String>,
    pub inserted_silence: BTreeMap<String, f64>,
    pub screen: Option<Value>,
    pub has_notes: bool,
}

fn object(value: Value) -> Fields {
    match value {
        Value::Object(fields) => fields,
        _ => Fields::new(),
    }
}

fn set(fields: &mut Fields, key: &str, value: impl Into<Value>) {
    fields.insert(key.to_owned(), value.into());
}

fn participants_of(event: Option<&Value>) -> Value {
    event.and_then(|event| event.get("participants")).cloned().unwrap_or_else(|| json!([]))
}

fn seconds(duration: f64) -> i64 {
    duration.round() as i64
}

pub fn initial(
    title: &str,
    app: Option<&str>,
    event: Option<&Value>,
    kind: MeetingKind,
    start: &str,
) -> Fields {
    let is_note = kind == MeetingKind::Notes;
    let mut meta = object(json!({
        "version": META_VERSION,
        "title": title,
        "title_source": if event.is_some() { "calendar" } else { "app" },
        "start": start,
        "app": if is_note { "Notes" } else { app.unwrap_or("manual") },
        "state": if is_note { "notes" } else { "recording" },
        "kind": if is_note { "notes" } else { "meeting" },
        "participants": participants_of(event),
    }));
    if let Some(event) = event {
        set(&mut meta, "event", event.clone());
    }
    meta
}

pub fn closing(mut meta: Fields, recording: &Recording, end: &str) -> Fields {
    let silence: Fields = recording
        .inserted_silence
        .iter()
        .map(|(track, seconds)| (track.clone(), json!((seconds * 10.0).round() / 10.0)))
        .collect();
    set(&mut meta, "end", end);
    set(&mut meta, "duration_s", seconds(recording.duration));
    set(&mut meta, "state", "recorded");
    set(&mut meta, "microphone", recording.microphones.clone());
    set(&mut meta, "meeting_audio", recording.sources.clone());
    set(&mut meta, "incidents", recording.incidents.clone());
    set(&mut meta, "inserted_silence_s", silence);
    if let Some(screen) = &recording.screen {
        set(&mut meta, "screen", screen.clone());
    }
    set(&mut meta, "notes", recording.has_notes);
    meta
}

pub fn as_note(mut meta: Fields, duration: f64, end: &str) -> Fields {
    set(&mut meta, "kind", "notes");
    set(&mut meta, "state", "notes");
    set(&mut meta, "end", end);
    set(&mut meta, "duration_s", seconds(duration));
    set(&mut meta, "warnings", vec![text!("recording discarded: notes kept")]);
    meta
}

pub fn reassigned(mut meta: Fields, title: &str, event: Option<&Value>) -> Fields {
    set(&mut meta, "title", title);
    set(&mut meta, "title_source", if event.is_some() { "calendar" } else { "app" });
    set(&mut meta, "participants", participants_of(event));
    match event {
        Some(event) => set(&mut meta, "event", event.clone()),
        None => drop(meta.remove("event")),
    }
    meta
}

pub fn screen(file: &str, offset: f64, frames: u64, source: &str, megabytes: u64) -> Value {
    json!({
        "file": file,
        "offset_s": (offset * 100.0).round() / 100.0,
        "frames": frames,
        "source": source,
        "mb": megabytes,
    })
}

pub fn incident(text: &str, elapsed: f64) -> String {
    let seconds = elapsed.max(0.0) as u64;
    format!("{:02}:{:02}:{:02} {text}", seconds / 3600, seconds % 3600 / 60, seconds % 60)
}

pub fn is_processed(state: &str) -> bool {
    matches!(state, "transcribed" | "summarized")
}

pub fn text_of<'a>(meta: &'a Fields, key: &str) -> Option<&'a str> {
    meta.get(key).and_then(Value::as_str)
}
