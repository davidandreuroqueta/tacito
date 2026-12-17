use crate::files;
use serde::{Deserialize, Serialize};
use serde_json::{Map, Value};
use std::fs;
use std::path::{Path, PathBuf};

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Preferences {
    pub with_screen: bool,
    pub open_notes: bool,
    pub background_transcription: Option<bool>,
    pub show_live_transcript: bool,
    pub agenda_written: Option<String>,
    pub assistant_open: bool,
    pub hidden_when_sharing: bool,
    pub shown_before: bool,
    pub windows: Map<String, Value>,
}

impl Default for Preferences {
    fn default() -> Preferences {
        Preferences {
            with_screen: false,
            open_notes: true,
            background_transcription: None,
            show_live_transcript: false,
            agenda_written: None,
            assistant_open: true,
            hidden_when_sharing: true,
            shown_before: false,
            windows: Map::new(),
        }
    }
}

pub struct PreferencesFile {
    path: PathBuf,
    current: Preferences,
}

impl PreferencesFile {
    pub fn open(path: &Path) -> PreferencesFile {
        let stored = fs::read(path).ok().and_then(|data| serde_json::from_slice(&data).ok());
        PreferencesFile { path: path.to_path_buf(), current: stored.unwrap_or_default() }
    }

    pub fn get(&self) -> &Preferences {
        &self.current
    }

    pub fn change(&mut self, edit: impl FnOnce(&mut Preferences)) {
        let before = self.current.clone();
        edit(&mut self.current);
        if self.current == before {
            return;
        }
        let data = serde_json::to_vec_pretty(&self.current).unwrap_or_default();
        let saved = self.path.parent().map_or(Ok(()), files::create_private_folder);
        if let Err(error) = saved.and_then(|()| files::write_atomic(&self.path, &data)) {
            crate::log!("preferences: not saved: {error}");
        }
    }
}

#[cfg(test)]
mod tests {
    use super::{Preferences, PreferencesFile};
    use std::fs;

    #[test]
    fn a_changed_preference_survives_a_restart() {
        let folder = tempfile::tempdir().unwrap();
        let path = folder.path().join("data").join("preferences.json");
        let mut file = PreferencesFile::open(&path);
        assert_eq!(*file.get(), Preferences::default());
        file.change(|_| ());
        assert!(!path.exists());
        file.change(|preferences| preferences.with_screen = true);
        assert!(PreferencesFile::open(&path).get().with_screen);
        fs::write(&path, r#"{"open_notes": false}"#).unwrap();
        assert!(PreferencesFile::open(&path).get().assistant_open);
        assert!(!PreferencesFile::open(&path).get().open_notes);
    }
}
