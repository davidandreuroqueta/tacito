use std::fs;
use std::path::PathBuf;
use tacito_core::config::{Config, PromptMode, SystemAudio, meeting_apps};
use tacito_core::platform::{Folders, System};

fn folders() -> Folders {
    Folders { config: "/c".into(), data: "/d".into(), home: "/home/sam".into() }
}

fn load(text: &str, last: &Config) -> (Config, Option<String>) {
    let folder = tempfile::tempdir().unwrap();
    let path = folder.path().join("config.json");
    fs::write(&path, text).unwrap();
    let reading = Config::load(&path, last);
    (reading.value, reading.problem.map(|problem| problem.english))
}

#[test]
fn a_missing_file_means_the_defaults() {
    let folder = tempfile::tempdir().unwrap();
    let reading =
        Config::load(&folder.path().join("config.json"), &Config { me: "Sam".into(), ..Config::default() });
    assert_eq!((reading.value, reading.problem), (Config::default(), None));
}

#[test]
fn valid_values_are_used_and_the_rest_keep_the_last_valid_one() {
    let last = Config { end_after_s: 33.0, ..Config::default() };
    let text = r#"{"prompt": " Panel ", "system_audio": "global", "end_after_s": "soon", "me": "Sam", "live": null}"#;
    let (config, problem) = load(text, &last);
    assert_eq!((config.prompt, config.system_audio), (PromptMode::Panel, SystemAudio::Global));
    assert_eq!((config.me.as_str(), config.end_after_s), ("Sam", 33.0));
    assert!(config.live.background_transcription);
    assert!(problem.unwrap().contains("(end_after_s)"));
}

#[test]
fn a_broken_file_keeps_the_last_valid_settings() {
    let last = Config { me: "Sam".into(), ..Config::default() };
    let (config, problem) = load("{", &last);
    assert_eq!(config, last);
    assert!(problem.unwrap().contains("is not valid JSON"));
    let folder = tempfile::tempdir().unwrap();
    assert!(Config::load(folder.path(), &last).problem.unwrap().english.starts_with("I cannot read"));
}

#[test]
fn each_system_recognizes_its_meeting_apps() {
    let linux = Config { apps: meeting_apps(System::Linux), ..Config::default() };
    let name = |config: &Config, program: &str| {
        config.app_running_as(&[program.to_owned()]).map(|app| app.name.clone())
    };
    assert_eq!(name(&linux, "teams-for-linux").as_deref(), Some("Teams"));
    assert_eq!(name(&linux, "Google-Chrome").as_deref(), Some("Browser"));
    assert_eq!(name(&linux, "spotify"), None);
    let windows = Config { apps: meeting_apps(System::Windows), ..Config::default() };
    assert_eq!(name(&windows, "ms-teams.exe").as_deref(), Some("Teams"));
    assert!(windows.app_named("Browser").unwrap().browser && windows.app_named("Skype").is_none());
}

#[test]
fn the_pipeline_needs_a_python_that_runs() {
    let problem = |python: &str| {
        Config { python: python.into(), ..Config::default() }
            .pipeline_problem(&folders())
            .map(|said| said.english)
    };
    assert!(problem(" ").unwrap().starts_with("The pipeline environment is missing"));
    assert!(problem("~/nowhere/python").unwrap().contains("cannot run"));
    let current = std::env::current_exe().unwrap();
    assert_eq!(problem(&current.display().to_string()), None);
}

#[test]
fn the_meetings_folder_can_start_at_home() {
    assert_eq!(
        Config::default().meetings_folder(&folders()),
        PathBuf::from("/home/sam").join("Documents/Tacito")
    );
}
