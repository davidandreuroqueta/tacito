use crate::support::World;
use serde_json::{Value, json};
use std::fs;
use std::path::Path;
use std::time::{Duration, Instant};
use tacito_engine::{MenuAction, Message};

#[test]
fn the_first_launch_shows_the_window_and_later_ones_only_when_asked() {
    let mut world = World::new(json!({}));
    world.engine.start(false);
    assert_eq!(world.seen.borrow().windows[0].0, "main");
    world.seen.borrow_mut().windows.clear();
    world.engine.start(false);
    assert!(world.seen.borrow().windows.is_empty());
    world.engine.handle(Message::Reopen);
    assert_eq!(world.seen.borrow().windows.len(), 1);
}

#[cfg(unix)]
#[test]
fn only_the_user_can_read_the_meetings_folder() {
    use std::os::unix::fs::PermissionsExt;
    let mut world = World::new(json!({}));
    world.engine.start(false);
    let folder = fs::metadata(world.home.path().join("meetings")).unwrap();
    assert_eq!(folder.permissions().mode() & 0o777, 0o700);
}

#[test]
fn a_window_receives_the_state_and_each_change_once() {
    let mut world = World::new(json!({"me": "Sam"}));
    let ready = world.call("window.ready", json!({"window": "main"}));
    assert_eq!((ready["ok"]["me"].as_str(), ready["ok"]["phase"].as_str()), (Some("Sam"), Some("listening")));
    let before = world.events("state").len();
    world.engine.publish();
    assert_eq!(world.events("state").len(), before);
    world.call("app.menu", json!({"action": "pause"}));
    assert_eq!(world.events("state").last().unwrap()["phase"], "paused");
    world.call("preferences.set", json!({"with_screen": true, "background_transcription": false}));
    let preferences = world.events("state").last().unwrap()["preferences"].clone();
    assert_eq!(
        (&preferences["with_screen"], &preferences["background_transcription"]),
        (&json!(true), &json!(false))
    );
    world.engine.handle(Message::WindowsGone);
    world.seen.borrow_mut().messages.clear();
    world.menu(MenuAction::Pause);
    assert!(world.seen.borrow().messages.is_empty());
}

#[test]
fn a_loose_note_is_saved_with_its_times_and_an_empty_one_disappears() {
    let mut world = World::new(json!({}));
    world.engine.start(false);
    world.engine.handle(Message::NotesShortcut);
    let folder = world.meetings()[0].clone();
    let opened = world.call("notes.read", json!({}));
    let generation = opened["ok"]["generation"].clone();
    let written = world.call("notes.write", json!({"generation": generation, "text": "One\nTwo"}));
    assert_eq!(written["ok"]["times"].as_array().unwrap().len(), 2);
    assert_eq!(world.call("notes.write", json!({"generation": 1, "text": "Stale"}))["ok"], Value::Null);
    let png = world.call("notes.screenshot", json!({"png": "iVBORw0KGgo="}));
    assert_eq!(png["ok"]["path"], "screenshots/001.png");
    world.engine.handle(Message::NotesShortcut);
    assert_eq!(fs::read_to_string(folder.join("notes.md")).unwrap(), "One\nTwo");
    world.menu(MenuAction::NewNote);
    assert_eq!(world.meetings().len(), 2);
    world.call("notes.edit", json!({"folder": folder}));
    assert_eq!(world.meetings(), [folder]);
}

#[test]
fn a_fresh_note_becomes_the_notes_of_the_recording() {
    let mut world = World::new(json!({}));
    world.menu(MenuAction::NewNote);
    let note = world.meetings()[0].clone();
    let generation = world.call("notes.read", json!({}))["ok"]["generation"].clone();
    world.call("notes.write", json!({"generation": generation, "text": "Agenda"}));
    world.menu(MenuAction::Record { with_screen: Some(false) });
    world.until("capturing", |world| world.engine.active.as_ref().is_some_and(|active| active.capturing));
    let recording = world.engine.active.as_ref().unwrap().folder.clone();
    assert!(!note.exists());
    assert_eq!(fs::read_to_string(recording.join("notes.md")).unwrap(), "Agenda");
    assert!(world.engine.notebook.as_ref().unwrap().recording);
}

#[test]
fn a_meeting_is_read_with_everything_in_its_folder() {
    let mut world = World::new(json!({}));
    let folder = world.home.path().join("meeting");
    fs::create_dir_all(folder.join("live")).unwrap();
    fs::write(folder.join("meta.json"), json!({"version": 3, "title": "Review"}).to_string()).unwrap();
    fs::write(folder.join("notes.md"), "Hello").unwrap();
    fs::write(
        folder.join("live").join("answers.jsonl"),
        "{\"mode\": \"minute\", \"answer\": \"Yes\"}\nbroken\n",
    )
    .unwrap();
    fs::write(folder.join("voices.json"), r#"{"voices": [{"id": "Speaker 1", "name": null}]}"#).unwrap();
    world.call("window.ready", json!({"window": "main"}));
    let read = world.call("meeting.read", json!({"folder": folder}))["ok"].clone();
    assert_eq!((read["meta"]["title"].as_str(), read["notes"].as_str()), (Some("Review"), Some("Hello")));
    assert_eq!(read["answers"].as_array().unwrap().len(), 1);
    assert_eq!(read["voices"]["voices"][0]["id"], "Speaker 1");
    assert_eq!(world.call("email.save", json!({"folder": folder, "text": "Dear"}))["ok"], Value::Null);
    assert_eq!(fs::read_to_string(folder.join("email.md")).unwrap(), "Dear");
    world.call("notes.goals", json!({"folder": folder, "goals": [{"text": "Agree on dates"}]}));
    world.until("goals", |_| folder.join("brief.json").exists());
    world.call("open.meeting", json!({"folder": folder}));
    assert_eq!(world.seen.borrow().windows.last().unwrap().1["meeting"], json!(folder));
    let refused = world.call("clip.play", json!({"folder": folder, "file": "../x", "start": 1, "key": "a"}));
    assert!(refused.get("error").is_some());
}

#[test]
fn only_web_and_mail_addresses_are_opened() {
    let mut world = World::new(json!({}));
    world.call("window.ready", json!({"window": "main"}));
    world.call("open.url", json!({"url": "file:///etc/passwd"}));
    assert!(world.seen.borrow().opened.is_empty());
    world.call("open.url", json!({"url": "https://example.com"}));
    assert_eq!(world.seen.borrow().opened, ["https://example.com"]);
    world.menu(MenuAction::Configuration);
    world.menu(MenuAction::LoginItem);
    assert!(world.seen.borrow().login_item && world.seen.borrow().opened[1].ends_with("config.json"));
}

#[test]
fn without_notifications_notices_use_the_panel() {
    let mut world = World::new(json!({}));
    world.seen.borrow_mut().notifications_missing = true;
    world.engine.notify("Title", "Body", Some("/meeting"));
    let shown = world.seen.borrow().windows[0].1.clone();
    assert_eq!((shown["kind"].as_str(), shown["opens"].as_bool()), (Some("notice"), Some(true)));
    let id = shown["id"].as_str().unwrap().to_owned();
    world.engine.handle(Message::Notified { id, action: "open".into() });
    assert_eq!(world.seen.borrow().windows[1].1["meeting"], "/meeting");
}

#[test]
fn the_address_of_a_private_calendar_is_kept_as_a_secret() {
    let mut world = World::new(json!({}));
    world.call("window.ready", json!({"window": "main"}));
    let wrong = world.call("calendar.add", json!({"kind": "link", "secret": "http://example.com/a.ics"}));
    assert_eq!(wrong["error"], "The address of a calendar must start with https://");
    assert!(world.secrets.0.lock().unwrap().is_empty());
}

#[test]
fn searching_from_the_tray_opens_the_main_window_on_its_search() {
    let mut world = World::new(json!({}));
    world.menu(MenuAction::Search);
    assert_eq!(world.seen.borrow().windows, [("main".to_owned(), json!({"search": true}))]);
}

#[test]
fn a_cancelled_screenshot_says_nothing() {
    let mut world = World::new(json!({}));
    world.menu(MenuAction::NewNote);
    let shown = world.seen.borrow().windows.len();
    world.engine.handle(Message::Region(Ok(Vec::new())));
    assert!(world.events("screenshot").is_empty());
    assert_eq!(world.seen.borrow().windows.len(), shown);
}

#[test]
fn notes_that_cannot_be_saved_stay_open_until_they_are() {
    let mut world = World::new(json!({}));
    world.menu(MenuAction::NewNote);
    let folder = world.meetings()[0].clone();
    let file = folder.join("notes.md");
    let generation = world.call("notes.read", json!({}))["ok"]["generation"].clone();
    fs::create_dir(&file).unwrap();
    world.call("notes.write", json!({"generation": generation, "text": "Agenda"}));
    world.engine.save_due_notes(Instant::now() + Duration::from_secs(5));
    assert!(!world.engine.last_error.is_empty());
    world.menu(MenuAction::NewNote);
    assert_eq!(world.meetings(), [folder]);
    assert_eq!(world.engine.notebook.as_ref().unwrap().store.text, "Agenda");
    fs::remove_dir(&file).unwrap();
    world.engine.save_due_notes(Instant::now() + Duration::from_secs(60));
    assert_eq!(fs::read_to_string(&file).unwrap(), "Agenda");
    world.menu(MenuAction::NewNote);
    assert_eq!(world.meetings().len(), 2);
}

#[test]
fn a_pipeline_of_another_version_asks_to_be_set_up_again() {
    let mut world = World::new(json!({}));
    let runtime = world.home.path().join("data").join("runtime");
    fs::create_dir_all(&runtime).unwrap();
    let state = |world: &World| world.engine.checks()[0]["state"].clone();
    for (python, version, expected) in [
        (runtime.join("python"), None, "undecided"),
        (runtime.join("python"), Some("1.2.2"), "undecided"),
        (runtime.join("python"), Some("1.2.3"), "allowed"),
        (world.home.path().join("own-python"), Some("1.2.2"), "allowed"),
    ] {
        program(&python);
        let _ = fs::remove_file(runtime.join("version"));
        if let Some(version) = version {
            fs::write(runtime.join("version"), version).unwrap();
        }
        world.engine.config.python = python.display().to_string();
        assert_eq!(state(&world), expected, "{version:?}");
    }
}

#[cfg(unix)]
fn program(path: &Path) {
    use std::os::unix::fs::PermissionsExt;
    fs::write(path, "").unwrap();
    fs::set_permissions(path, fs::Permissions::from_mode(0o755)).unwrap();
}

#[cfg(windows)]
fn program(path: &Path) {
    fs::write(path, "").unwrap();
}
