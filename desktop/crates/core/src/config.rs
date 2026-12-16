use crate::l10n::Phrase;
use crate::legacy::{self, Kind};
use crate::phrase;
use crate::platform::{CURRENT, Folders, System};
use serde::de::DeserializeOwned;
use serde::{Deserialize, Serialize};
use serde_json::{Map, Value};
use std::fs;
use std::io::ErrorKind;
use std::path::{Path, PathBuf};

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct MeetingApp {
    pub name: String,
    pub bundles: Vec<String>,
    #[serde(default)]
    pub browser: bool,
}

impl MeetingApp {
    fn new(name: &str, programs: &[&str], browser: bool) -> MeetingApp {
        let bundles = programs.iter().map(|program| (*program).to_owned()).collect();
        MeetingApp { name: name.to_owned(), bundles, browser }
    }

    pub fn runs_as(&self, program: &str) -> bool {
        let program = program.to_lowercase();
        self.bundles.iter().any(|prefix| program.starts_with(&prefix.to_lowercase()))
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum PromptMode {
    Auto,
    Panel,
    Notification,
    Both,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum SystemAudio {
    App,
    Global,
}

#[derive(Clone, Debug, PartialEq, Serialize)]
pub struct Config {
    pub meetings_dir: String,
    pub apps: Vec<MeetingApp>,
    pub detect_after_s: f64,
    pub end_after_s: f64,
    pub max_hours: f64,
    pub min_seconds: f64,
    pub prompt: PromptMode,
    pub system_audio: SystemAudio,
    pub use_calendar: bool,
    pub calendar_margin_min: f64,
    pub ignored_calendars: Vec<String>,
    pub python: String,
    pub use_meeting_microphone: bool,
    pub live: LiveConfig,
    pub me: String,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct LiveConfig {
    #[serde(default = "enabled")]
    pub background_transcription: bool,
}

fn enabled() -> bool {
    true
}

impl Default for Config {
    fn default() -> Config {
        Config {
            meetings_dir: "~/Documents/Tacito".into(),
            apps: meeting_apps(CURRENT),
            detect_after_s: 5.0,
            end_after_s: 20.0,
            max_hours: 4.0,
            min_seconds: 30.0,
            prompt: PromptMode::Auto,
            system_audio: SystemAudio::App,
            use_calendar: true,
            calendar_margin_min: 10.0,
            ignored_calendars: vec!["birthdays".into(), "holidays".into()],
            python: String::new(),
            use_meeting_microphone: true,
            live: LiveConfig { background_transcription: true },
            me: "Me".into(),
        }
    }
}

pub fn meeting_apps(system: System) -> Vec<MeetingApp> {
    match system {
        System::Linux => vec![
            MeetingApp::new("Teams", &["teams", "com.github.IsmaelMartinez.teams_for_linux"], false),
            MeetingApp::new("Zoom", &["zoom", "us.zoom.Zoom"], false),
            MeetingApp::new("Slack", &["slack", "com.slack.Slack"], false),
            MeetingApp::new("Webex", &["webex", "CiscoCollabHost", "com.cisco.webex"], false),
            MeetingApp::new(
                "Browser",
                &[
                    "chrome",
                    "google-chrome",
                    "chromium",
                    "firefox",
                    "brave",
                    "msedge",
                    "microsoft-edge",
                    "vivaldi",
                    "opera",
                    "zen",
                    "librewolf",
                    "epiphany",
                    "com.google.Chrome",
                    "org.mozilla.firefox",
                    "com.brave.Browser",
                    "com.microsoft.Edge",
                    "org.chromium.Chromium",
                ],
                true,
            ),
        ],
        System::Windows => vec![
            MeetingApp::new("Teams", &["ms-teams", "teams.exe"], false),
            MeetingApp::new("Zoom", &["zoom.exe", "cpthost.exe"], false),
            MeetingApp::new("Slack", &["slack.exe"], false),
            MeetingApp::new("Webex", &["webex", "ciscocollabhost.exe", "atmgr.exe"], false),
            MeetingApp::new(
                "Browser",
                &[
                    "chrome.exe",
                    "msedge.exe",
                    "firefox.exe",
                    "brave.exe",
                    "vivaldi.exe",
                    "opera.exe",
                    "arc.exe",
                    "zen.exe",
                ],
                true,
            ),
        ],
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Reading<T> {
    pub value: T,
    pub problem: Option<Phrase>,
}

impl Config {
    pub fn load(path: &Path, fallback: &Config) -> Reading<Config> {
        let shown = path.display().to_string();
        let data = match fs::read(path) {
            Ok(data) => data,
            Err(error) if error.kind() == ErrorKind::NotFound => {
                return Reading { value: Config::default(), problem: None };
            }
            Err(_) => {
                let problem = phrase!("I cannot read %@; using the last valid settings", shown);
                return Reading { value: fallback.clone(), problem: Some(problem) };
            }
        };
        let Some(Value::Object(fields)) = legacy::read(Kind::Config, &data) else {
            let problem = phrase!("%@ is not valid JSON; using the last valid settings", shown);
            return Reading { value: fallback.clone(), problem: Some(problem) };
        };
        let (config, rejected) = Config::from_fields(fields, fallback);
        let problem = (!rejected.is_empty()).then(|| {
            phrase!(
                "%@ has invalid values (%@); those keep their last valid value",
                shown,
                rejected.join(", ")
            )
        });
        Reading { value: config, problem }
    }

    fn from_fields(fields: Map<String, Value>, last: &Config) -> (Config, Vec<String>) {
        let default = Config::default();
        let mut reader = FieldReader { fields, rejected: Vec::new() };
        let config = Config {
            meetings_dir: reader.value("meetings_dir", default.meetings_dir, &last.meetings_dir),
            apps: reader.value("apps", default.apps, &last.apps),
            detect_after_s: reader.value("detect_after_s", default.detect_after_s, &last.detect_after_s),
            end_after_s: reader.value("end_after_s", default.end_after_s, &last.end_after_s),
            max_hours: reader.value("max_hours", default.max_hours, &last.max_hours),
            min_seconds: reader.value("min_seconds", default.min_seconds, &last.min_seconds),
            prompt: reader.choice("prompt", default.prompt, &last.prompt),
            system_audio: reader.choice("system_audio", default.system_audio, &last.system_audio),
            use_calendar: reader.value("use_calendar", default.use_calendar, &last.use_calendar),
            calendar_margin_min: reader.value(
                "calendar_margin_min",
                default.calendar_margin_min,
                &last.calendar_margin_min,
            ),
            ignored_calendars: reader.value(
                "ignored_calendars",
                default.ignored_calendars,
                &last.ignored_calendars,
            ),
            python: reader.value("python", default.python, &last.python),
            use_meeting_microphone: reader.value(
                "use_meeting_microphone",
                default.use_meeting_microphone,
                &last.use_meeting_microphone,
            ),
            live: reader.value("live", default.live, &last.live),
            me: reader.value("me", default.me, &last.me),
        };
        (config, reader.rejected)
    }

    pub fn app_running_as(&self, programs: &[String]) -> Option<&MeetingApp> {
        self.apps.iter().find(|app| programs.iter().any(|program| app.runs_as(program)))
    }

    pub fn app_named(&self, name: &str) -> Option<&MeetingApp> {
        self.apps.iter().find(|app| app.name == name)
    }

    pub fn meetings_folder(&self, folders: &Folders) -> PathBuf {
        folders.expand(&self.meetings_dir)
    }

    pub fn interpreter(&self, folders: &Folders) -> Option<PathBuf> {
        (!self.python.trim().is_empty()).then(|| folders.expand(&self.python))
    }

    pub fn pipeline_problem(&self, folders: &Folders) -> Option<Phrase> {
        match self.interpreter(folders) {
            None => {
                Some(phrase!("The pipeline environment is missing: set it up in Settings › Transcription"))
            }
            Some(path) if !is_program(&path) => Some(phrase!(
                "The pipeline Python cannot run (%@): set it up again in Settings › Transcription",
                path.display().to_string()
            )),
            Some(_) => None,
        }
    }
}

#[cfg(unix)]
fn is_program(path: &Path) -> bool {
    use std::os::unix::fs::PermissionsExt;
    fs::metadata(path).is_ok_and(|info| info.is_file() && info.permissions().mode() & 0o111 != 0)
}

#[cfg(windows)]
fn is_program(path: &Path) -> bool {
    path.is_file()
}

struct FieldReader {
    fields: Map<String, Value>,
    rejected: Vec<String>,
}

impl FieldReader {
    fn value<T: DeserializeOwned + Clone>(&mut self, key: &str, default: T, last: &T) -> T {
        match self.fields.get(key) {
            None | Some(Value::Null) => default,
            Some(value) => serde_json::from_value(value.clone()).unwrap_or_else(|_| {
                self.rejected.push(key.to_owned());
                last.clone()
            }),
        }
    }

    fn choice<T: DeserializeOwned + Clone>(&mut self, key: &str, default: T, last: &T) -> T {
        if let Some(Value::String(text)) = self.fields.get_mut(key) {
            *text = text.trim().to_lowercase();
        }
        self.value(key, default, last)
    }
}
