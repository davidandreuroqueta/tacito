use crate::engine::Engine;
use serde_json::{Value, json};
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::Arc;
use tacito_audio::read_clip;
use tacito_core::commands::Lane;
use tacito_core::l10n::Phrase;
use tacito_core::legacy::{self, Kind};
use tacito_core::{archive, files, log, meeting_files, phrase, platform, project};

fn document(kind: Kind, name: &str, folder: &Path) -> Value {
    let data = fs::read(meeting_files::path(name, folder)).unwrap_or_default();
    legacy::read(kind, &data).unwrap_or_default()
}

fn contents(name: &str, folder: &Path) -> Option<String> {
    fs::read_to_string(meeting_files::path(name, folder)).ok()
}

fn live_answers(folder: &Path) -> Vec<Value> {
    let lines = contents(meeting_files::LIVE_ANSWERS, folder).unwrap_or_default();
    lines.lines().filter_map(|line| legacy::read(Kind::LiveAnswer, line.as_bytes())).collect()
}

fn audio(files: &[String]) -> Value {
    let found = ["me", "others", "room"]
        .into_iter()
        .filter_map(|track| Some((track.to_owned(), meeting_files::audio_of(track, files)?.into())));
    Value::Object(found.collect())
}

pub fn read(folder: &Path) -> Value {
    let files: Vec<String> = files::names_in(folder).into_iter().collect();
    let meta = archive::read(folder);
    json!({
        "folder": folder,
        "name": files::name_of(folder),
        "project": project::decision(&meta),
        "meta": meta,
        "audio": audio(&files),
        "has_transcript": files.iter().any(|name| name == meeting_files::TRANSCRIPT_MARKDOWN),
        "notes": contents(meeting_files::NOTES_MARKDOWN, folder),
        "transcript": document(Kind::Transcript, meeting_files::TRANSCRIPT, folder),
        "summary": document(Kind::Summary, meeting_files::SUMMARY, folder),
        "summary_markdown": contents(meeting_files::SUMMARY_MARKDOWN, folder),
        "email": contents(meeting_files::EMAIL, folder),
        "voices": document(Kind::Voices, meeting_files::VOICES, folder),
        "brief": document(Kind::Brief, meeting_files::BRIEF, folder),
        "answers": live_answers(folder),
        "live_panel": document(Kind::LivePanel, meeting_files::LIVE_PANEL, folder),
        "live_cards": document(Kind::LiveCards, meeting_files::LIVE_CARDS, folder),
    })
}

pub fn unnamed_voices(folder: &Path) -> usize {
    let voices = document(Kind::Voices, meeting_files::VOICES, folder);
    let voices = voices.get("voices").and_then(Value::as_array).cloned().unwrap_or_default();
    let named =
        |voice: &&Value| voice.get("name").and_then(Value::as_str).is_some_and(|name| !name.is_empty());
    voices.iter().filter(|voice| !named(voice)).count()
}

pub struct ClipRequest {
    pub file: PathBuf,
    pub start: f64,
    pub end: f64,
    pub key: String,
}

impl ClipRequest {
    pub fn read(given: &Value) -> Option<ClipRequest> {
        let text = |key: &str| given.get(key).and_then(Value::as_str);
        let number = |key: &str| given.get(key).and_then(Value::as_f64);
        let name = text("file").filter(|name| !name.contains(['/', '\\']) && !name.starts_with('.'))?;
        let start = number("start")?.max(0.0);
        Some(ClipRequest {
            file: Path::new(text("folder")?).join(name),
            start,
            end: start + number("seconds").unwrap_or(60.0),
            key: text("key")?.to_owned(),
        })
    }
}

impl Engine {
    pub fn meeting_changed(&mut self, folder: &Path) {
        self.tell("meeting", json!({"folder": folder}));
    }

    pub fn play(
        &mut self,
        clip: ClipRequest,
        then: impl FnOnce(&mut Engine, Result<Value, Phrase>) + Send + 'static,
    ) {
        self.recorder.stop_playback();
        let Some(program) = platform::find_program("ffmpeg", &self.folders.home) else {
            then(self, Err(phrase!("I cannot play the audio: %@", "ffmpeg")));
            return;
        };
        let recorder = Arc::clone(&self.recorder);
        let ClipRequest { file, start, end, key } = clip;
        let prepare = move || read_clip(&program, &file, start, end).map(|samples| recorder.play(samples));
        self.work(Lane::Files, prepare, move |engine, played| {
            if played.is_ok() {
                engine.tell("clip", json!({"key": key}));
            }
            then(engine, played.map(|()| Value::Null));
        });
    }

    pub fn save_email(&mut self, folder: &Path, text: &str) -> Result<Value, Phrase> {
        let path = meeting_files::path(meeting_files::EMAIL, folder);
        if !folder.join(meeting_files::META).exists() {
            return Err(Phrase::verbatim("meta.json"));
        }
        files::write_atomic(&path, text.as_bytes()).map_err(|error| {
            log!("email: could not save email.md: {error}");
            Phrase::verbatim(error.to_string())
        })?;
        Ok(Value::Null)
    }
}
