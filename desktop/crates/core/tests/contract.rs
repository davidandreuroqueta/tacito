use serde_json::{Value, json};
use std::fs;
use std::path::PathBuf;
use tacito_core::brief;
use tacito_core::config::Config;
use tacito_core::legacy::{self, Kind};
use tacito_core::marks::ParagraphMarks;
use tacito_core::meta::{self, MeetingKind, Recording};
use tacito_core::project::{self, Decision, Source};
use tacito_core::reply;

fn path(name: &str) -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("../../../Tests/ContractSamples")
        .join(format!("{name}.json"))
}

fn sample(name: &str) -> Value {
    serde_json::from_slice(&fs::read(path(name)).unwrap()).unwrap()
}

#[test]
fn the_meta_of_a_recording_has_the_keys_of_the_contract() {
    let expected = sample("meta.created");
    let text = |value: &Value| value.as_str().unwrap().to_owned();
    let list = |key: &str| expected[key].as_array().unwrap().iter().map(text).collect::<Vec<_>>();
    let silence = expected["inserted_silence_s"].as_object().unwrap();
    let recording = Recording {
        duration: expected["duration_s"].as_f64().unwrap(),
        microphones: list("microphone"),
        sources: list("meeting_audio"),
        incidents: list("incidents"),
        inserted_silence: silence
            .iter()
            .map(|(track, time)| (track.clone(), time.as_f64().unwrap()))
            .collect(),
        screen: Some(meta::screen("screen.mp4", 0.4, 12, "Display 1", 3)),
        has_notes: true,
    };
    let (title, start, end) = (text(&expected["title"]), text(&expected["start"]), text(&expected["end"]));
    let event = expected.get("event");
    let created = meta::initial(&title, expected["app"].as_str(), event, MeetingKind::Meeting, &start);
    assert_eq!(Value::Object(meta::closing(created, &recording, &end)), expected);
}

fn keys(document: &Value) -> Vec<String> {
    let entry = document.get(0).unwrap_or(document);
    entry.as_object().unwrap().keys().cloned().collect()
}

#[test]
fn files_of_older_versions_read_like_the_current_ones() {
    for (kind, name) in [
        (Kind::Summary, "summary"),
        (Kind::LivePanel, "live-panel"),
        (Kind::LiveAnswer, "live-answer"),
        (Kind::LiveCards, "live-cards"),
    ] {
        assert_eq!(
            legacy::upgrade(kind, sample(&format!("legacy-minute/{name}"))),
            legacy::upgrade(kind, sample(name))
        );
    }
    for (kind, name) in [
        (Kind::Meta, "meta.created"),
        (Kind::Meta, "meta.processed"),
        (Kind::Transcript, "transcript"),
        (Kind::Voices, "voices"),
        (Kind::VoiceLibrary, "voice-library"),
        (Kind::Notes, "notes"),
        (Kind::Brief, "brief"),
        (Kind::LivePanel, "live-panel"),
    ] {
        let upgraded = legacy::upgrade(kind, sample(&format!("legacy-v2/{name}")));
        let current = sample(name);
        let known = keys(&current);
        let missing: Vec<String> = keys(&upgraded).into_iter().filter(|key| !known.contains(key)).collect();
        assert!(missing.is_empty(), "{name}: {missing:?}");
        assert_eq!(legacy::upgrade(kind, current.clone()), current, "{name}");
    }
}

#[test]
fn the_configuration_of_the_contract_is_valid() {
    for name in ["config", "legacy-v2/config"] {
        let reading = Config::load(&path(name), &Config::default());
        assert_eq!(reading.problem, None, "{name}");
        assert_eq!(reading.value.detect_after_s, 5.0);
        assert!(reading.value.meetings_dir.starts_with("~/"));
    }
}

#[test]
fn every_command_answer_is_understood() {
    for name in [
        "stdout-after",
        "stdout-ask",
        "stdout-brief-event",
        "stdout-connections",
        "stdout-email",
        "stdout-glossary",
        "stdout-live-mode",
        "stdout-live-panel",
        "stdout-live-segments",
        "stdout-live-transcribe",
        "stdout-models",
        "stdout-plugins-catalog",
        "stdout-plugins-list",
        "stdout-settings",
        "stdout-task",
        "stdout-usage",
    ] {
        assert!(reply::parse(&sample(name).to_string(), 0).is_ok(), "{name}");
    }
    for name in ["stdout-search", "stdout-list"] {
        assert!(!reply::parse_list(name, &sample(name).to_string(), 0).unwrap().is_empty());
    }
    assert!(reply::parse_naming(&sample("stdout-name-voices").to_string()).is_ok());
    let person = json!({"id": 2, "result": {"content": [{"text": sample("stdout-mcp-person").to_string()}]}});
    assert_eq!(reply::parse_person(&person.to_string()).unwrap()["name"], "Alice Martin");
}

#[test]
fn notes_and_goals_are_restored() {
    let json = fs::read(path("notes")).unwrap();
    let marks = ParagraphMarks::load("# Acme renewal\nSend Bob the Globex pricing sheet", Some(&json), 99.0);
    assert_eq!(marks.times(), [1.0, 4.0]);
    let goals = brief::goals_in(&sample("brief"));
    assert_eq!(goals[0].text, "Close the Acme renewal date");
}

#[test]
fn the_agenda_has_the_keys_of_the_contract() {
    let expected = sample("today-agenda");
    let agenda = tacito_core::events::agenda(&[], chrono::Local::now(), &[]);
    assert_eq!(keys(&agenda), keys(&expected));
    assert_eq!(keys(&expected["events"][0]), ["end", "participants", "start", "title"]);
}

#[test]
fn the_project_of_a_meeting_and_the_list_of_projects_follow_the_contract() {
    let meta = sample("meta.project");
    let meta = meta.as_object().unwrap();
    let chosen = Decision { project: Some("Acme".to_owned()), source: Source::You };
    assert_eq!(project::decision(meta), Some(chosen.clone()));
    assert_eq!(project::clues(meta).series.as_deref(), Some("8F2C1D4E-0001"));
    assert_eq!(&project::assigned(meta.clone(), &chosen), meta);
    let list = project::read_list(&fs::read(path("projects")).unwrap());
    assert_eq!(list, ["Acme", "Northwind"]);
    let written: Value = serde_json::from_slice(&project::written_list(&list)).unwrap();
    assert_eq!(written, sample("projects"));
}
