use serde_json::Value;
use std::collections::{BTreeMap, BTreeSet};
use std::path::{Path, PathBuf};
use std::sync::LazyLock;

pub const META: &str = "meta.json";
pub const LOCK: &str = ".meeting.lock";
pub const TRANSCRIPT: &str = "transcript.json";
pub const TRANSCRIPT_MARKDOWN: &str = "transcript.md";
pub const SUMMARY: &str = "summary.json";
pub const SUMMARY_MARKDOWN: &str = "summary.md";
pub const NOTES: &str = "notes.json";
pub const NOTES_MARKDOWN: &str = "notes.md";
pub const VOICES: &str = "voices.json";
pub const EMAIL: &str = "email.md";
pub const BRIEF: &str = "brief.json";
pub const PIPELINE_LOG: &str = "pipeline.log";
pub const SCREENSHOTS: &str = "screenshots";
pub const LIVE: &str = "live";
pub const LIVE_ANSWERS: &str = "live/answers.jsonl";
pub const LIVE_PANEL: &str = "live/panel.json";
pub const LIVE_CARDS: &str = "live/cards.json";
pub const SCREEN: &str = "screen.mp4";
pub const ME_WAV: &str = "me.wav";
pub const OTHERS_WAV: &str = "others.wav";
const TRACKS: [&str; 3] = ["me", "others", "room"];

static LEGACY_NAMES: LazyLock<BTreeMap<String, String>> = LazyLock::new(|| {
    let document: Value = serde_json::from_str(include_str!("../../../../pipeline/tacito/legacy_keys.json"))
        .unwrap_or_default();
    let files = document.get("files").and_then(Value::as_object).cloned().unwrap_or_default();
    files.into_iter().filter_map(|(name, old)| Some((name, old.as_str()?.to_owned()))).collect()
});

pub fn legacy_name(name: &str) -> Option<&'static str> {
    LEGACY_NAMES.get(name).map(String::as_str)
}

pub fn path(name: &str, folder: &Path) -> PathBuf {
    let mut found = folder.to_path_buf();
    let mut walked = String::new();
    for part in name.split('/') {
        if !walked.is_empty() {
            walked.push('/');
        }
        walked.push_str(part);
        let current = found.join(part);
        let old = legacy_name(&walked).and_then(|old| old.rsplit('/').next()).map(|old| found.join(old));
        found = match old {
            Some(old) if !current.exists() && old.exists() => old,
            _ => current,
        };
    }
    found
}

pub fn audio_candidates(track: &str) -> Vec<String> {
    let old = format!("{track}.wav");
    let name = TRACKS
        .into_iter()
        .find(|name| legacy_name(&format!("{name}.wav")) == Some(old.as_str()))
        .unwrap_or(track);
    let current =
        [".recovered.m4a", ".recovered.wav", ".m4a", ".wav"].map(|suffix| format!("{name}{suffix}"));
    let older = current.iter().filter_map(|name| legacy_name(name)).map(str::to_owned).collect::<Vec<_>>();
    current.into_iter().chain(older).collect()
}

pub fn audio_of(track: &str, files: &[String]) -> Option<String> {
    audio_candidates(track).into_iter().find(|name| files.contains(name))
}

fn with_legacy(names: &[&'static str]) -> Vec<&'static str> {
    let older = names.iter().filter_map(|name| legacy_name(name));
    names.iter().copied().chain(older).collect()
}

pub fn own_media() -> Vec<&'static str> {
    with_legacy(&[ME_WAV, OTHERS_WAV, SCREEN, LIVE])
}

pub fn own_recording_files() -> BTreeSet<&'static str> {
    own_media().into_iter().chain([META, PIPELINE_LOG, BRIEF]).collect()
}

pub fn own_note_files() -> BTreeSet<&'static str> {
    with_legacy(&[NOTES_MARKDOWN, NOTES, SCREENSHOTS]).into_iter().collect()
}

pub fn is_own_temporary(name: &str) -> bool {
    if name == LOCK {
        return true;
    }
    let Some(mut base) = name.strip_suffix(".tmp") else { return false };
    if let Some((before, number)) = base.rsplit_once('.')
        && !number.is_empty()
        && number.chars().all(|digit| digit.is_ascii_digit())
    {
        base = before;
    }
    own_recording_files().contains(base) || own_note_files().contains(base)
}

#[cfg(test)]
mod tests {
    use super::{audio_candidates, audio_of, is_own_temporary, legacy_name, path};
    use std::fs;

    #[test]
    fn the_old_name_is_used_only_when_the_current_file_is_missing() {
        let folder = tempfile::tempdir().unwrap();
        let old = folder.path().join(legacy_name("notes.md").unwrap());
        fs::write(&old, "x").unwrap();
        assert_eq!(path("notes.md", folder.path()), old);
        fs::write(folder.path().join("notes.md"), "y").unwrap();
        assert_eq!(path("notes.md", folder.path()), folder.path().join("notes.md"));
        assert_eq!(path("live/cards.json", folder.path()), folder.path().join("live").join("cards.json"));
    }

    #[test]
    fn recovered_audio_goes_before_the_original() {
        assert_eq!(audio_candidates("others")[0], "others.recovered.m4a");
        let files = ["others.wav".to_owned(), "others.m4a".to_owned()];
        assert_eq!(audio_of("others", &files).as_deref(), Some("others.m4a"));
        assert_eq!(audio_of("me", &files), None);
    }

    #[test]
    fn temporary_files_of_the_app_are_recognized() {
        for name in [".meeting.lock", "meta.json.tmp", "notes.md.1234001.tmp"] {
            assert!(is_own_temporary(name), "{name}");
        }
        for name in ["report.tmp", "notes.md.x1.tmp", "meta.json"] {
            assert!(!is_own_temporary(name), "{name}");
        }
    }
}
