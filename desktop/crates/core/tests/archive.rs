use chrono::{Local, TimeZone};
use serde_json::{Value, json};
use std::collections::BTreeMap;
use std::fs;
use std::path::{Path, PathBuf};
use std::time::Duration;
use tacito_core::archive::{self, NewMeeting};
use tacito_core::meta::{MeetingKind, Recording};

const WAIT: Duration = Duration::from_secs(5);

fn create(base: &Path, title: &str, event: Option<&Value>, kind: MeetingKind) -> PathBuf {
    let now = Local.with_ymd_and_hms(2026, 12, 2, 10, 0, 0).unwrap();
    archive::create(base, &NewMeeting { title, app: Some("Teams"), event, kind }, now).unwrap()
}

#[test]
fn a_new_meeting_gets_its_own_private_folder() {
    let base = tempfile::tempdir().unwrap();
    let first = create(base.path(), "Budget review", None, MeetingKind::Meeting);
    let second = create(base.path(), "Budget review", None, MeetingKind::Meeting);
    assert!(first.ends_with("2026-12-02_1000_Budget-review"));
    assert!(second.ends_with("2026-12-02_1000_Budget-review-2"));
    let meta = archive::read(&first);
    assert_eq!(
        (&meta["state"], &meta["app"], &meta["version"]),
        (&json!("recording"), &json!("Teams"), &json!(3))
    );
    assert_eq!(meta["title_source"], "app");
    assert_eq!(
        archive::start(&first).unwrap().timestamp(),
        Local.with_ymd_and_hms(2026, 12, 2, 10, 0, 0).unwrap().timestamp()
    );
}

#[cfg(unix)]
#[test]
fn only_the_user_can_read_the_folder() {
    use std::os::unix::fs::PermissionsExt;
    let base = tempfile::tempdir().unwrap();
    let folder = create(base.path(), "Budget review", None, MeetingKind::Meeting);
    assert_eq!(fs::metadata(folder).unwrap().permissions().mode() & 0o777, 0o700);
}

#[test]
fn a_finished_recording_is_described() {
    let base = tempfile::tempdir().unwrap();
    let folder = create(base.path(), "Budget review", None, MeetingKind::Meeting);
    fs::write(folder.join("notes.md"), "x").unwrap();
    let recording = Recording {
        duration: 61.4,
        microphones: vec!["Built-in".into()],
        sources: vec!["Teams".into()],
        incidents: vec![tacito_core::meta::incident("the microphone changed", 3671.0)],
        inserted_silence: BTreeMap::from([("me".to_owned(), 0.26)]),
        screen: Some(tacito_core::meta::screen("screen.mp4", 1.234, 10, "screen", 2)),
        has_notes: false,
    };
    archive::close(&folder, &recording, WAIT).unwrap();
    let meta = archive::read(&folder);
    assert_eq!(
        (&meta["state"], &meta["duration_s"], &meta["notes"]),
        (&json!("recorded"), &json!(61), &json!(true))
    );
    assert_eq!(meta["inserted_silence_s"], json!({"me": 0.3}));
    assert_eq!(meta["incidents"], json!(["01:01:11 the microphone changed"]));
    assert_eq!(meta["screen"]["offset_s"], json!(1.23));
}

#[test]
fn changing_the_event_clears_the_brief_of_the_previous_one() {
    let base = tempfile::tempdir().unwrap();
    let first = json!({"id": "planner", "participants": ["Sam Taylor"]});
    let folder = create(base.path(), "Planner", Some(&first), MeetingKind::Meeting);
    assert_eq!(archive::read(&folder)["participants"], json!(["Sam Taylor"]));
    fs::write(folder.join("brief.json"), r##"{"brief_md": "# Planner", "goals": [{"text": "x"}]}"##).unwrap();
    let next = json!({"id": "rollout", "participants": ["Mia Chen"]});
    archive::reassign(&folder, "Rollout review", Some(&next), WAIT).unwrap();
    let meta = archive::read(&folder);
    assert_eq!((&meta["title"], &meta["participants"]), (&json!("Rollout review"), &json!(["Mia Chen"])));
    assert_eq!((&meta["event"]["id"], &meta["state"]), (&json!("rollout"), &json!("recording")));
    let brief: Value = serde_json::from_slice(&fs::read(folder.join("brief.json")).unwrap()).unwrap();
    assert!(tacito_core::brief::goals_in(&brief).is_empty());
    fs::remove_file(folder.join("brief.json")).unwrap();
    archive::reassign(&folder, "Teams 17:00", None, WAIT).unwrap();
    assert!(archive::read(&folder).get("event").is_none() && !folder.join("brief.json").exists());
}

#[test]
fn a_discarded_recording_with_notes_becomes_a_note() {
    let base = tempfile::tempdir().unwrap();
    let folder = create(base.path(), "Budget review", None, MeetingKind::Meeting);
    archive::convert_to_note(&folder, 12.0, WAIT).unwrap();
    let meta = archive::read(&folder);
    assert_eq!(
        (&meta["kind"], &meta["state"], &meta["duration_s"]),
        (&json!("notes"), &json!("notes"), &json!(12))
    );
    let note = create(base.path(), "Idea", None, MeetingKind::Notes);
    assert_eq!(archive::read(&note)["app"], "Notes");
}

#[test]
fn a_missing_folder_is_an_error_and_not_a_crash() {
    let base = tempfile::tempdir().unwrap();
    let missing = base.path().join("missing");
    assert!(archive::read(&missing).is_empty() && archive::start(&missing).is_none());
    let failure = archive::write(&serde_json::Map::new(), &missing).unwrap_err();
    assert!(failure.english.starts_with("I could not save meta.json"));
}
