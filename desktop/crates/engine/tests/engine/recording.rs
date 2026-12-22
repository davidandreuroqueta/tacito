use crate::support::World;
use chrono::{Local, TimeDelta};
use serde_json::json;
use std::fs;
use tacito_core::detection::Phase;
use tacito_core::events::{Attendee, Event};
use tacito_engine::{Entry, Icon, MenuAction, Message};

fn quick() -> serde_json::Value {
    json!({"detect_after_s": 0, "min_seconds": 30, "apps": [
        {"name": "Zoom", "bundles": ["zoom"]}, {"name": "Browser", "bundles": ["firefox"], "browser": true}]})
}

pub fn event(id: &str, title: &str, minutes: i64) -> Event {
    let start = Local::now() + TimeDelta::minutes(minutes);
    Event {
        id: id.into(),
        title: title.into(),
        start,
        end: start + TimeDelta::minutes(30),
        calendar: "Work".into(),
        organizer: None,
        attendees: vec![Attendee { name: "Alice Martin".into(), email: Some("alice@example.com".into()) }],
        declined: false,
        video_link: Some("https://zoom.us/j/1".into()),
    }
}

fn ask(world: &mut World) {
    world.microphone(&["zoom"]);
    world.engine.tick(Local::now());
    assert_eq!(world.engine.machine.phase, Phase::Asking);
}

#[test]
fn a_detected_meeting_is_asked_about_and_never_recorded_alone() {
    let mut world = World::new(quick());
    world.engine.agenda.events = vec![event("a", "Budget review", -1), event("b", "Retro", 3)];
    ask(&mut world);
    world.engine.publish();
    {
        let seen = world.seen.borrow();
        assert_eq!(seen.windows, [("prompt".to_owned(), json!({"kind": "question"}))]);
        let question = &seen.notifications[0];
        assert!(question.urgent && question.body.starts_with("Zoom · Budget review"));
        assert_eq!(question.actions.len(), 3);
        assert_eq!(seen.tray.as_ref().unwrap().icon, Icon::Asking);
    }
    assert!(!world.engine.flow.busy(world.engine.active.is_some()));
    assert!(world.labels().contains(&"Record this meeting".to_owned()));
    world.microphone(&[]);
    world.engine.machine.limits.end_after_s = 0.0;
    world.engine.tick(Local::now());
    assert_eq!(world.engine.machine.phase, Phase::Free);
    assert_eq!(world.seen.borrow().withdrawn, ["question"]);
}

#[test]
fn recording_writes_the_meeting_and_closes_it() {
    let mut world = World::new(quick());
    world.engine.agenda.events = vec![event("a", "Budget review", -1), event("b", "Retro", 3)];
    ask(&mut world);
    world.engine.handle(Message::Window(json!({"method": "question.choose", "params": {"index": 1}})));
    world.engine.handle(Message::Notified { id: "question".into(), action: "record".into() });
    world.until("capturing", |world| world.engine.active.as_ref().is_some_and(|active| active.capturing));
    let folder = world.meetings()[0].clone();
    assert_eq!(world.meta(&folder)["event"]["id"], "b");
    assert_eq!(world.meta(&folder)["state"], "recording");
    let request = world.recorder.requests.lock().unwrap()[0].clone();
    assert_eq!(request.app.unwrap().name, "Zoom");
    assert!(world.labels().contains(&"Recording: Retro".to_owned()));
    assert!(world.labels().contains(&"Mic ✓ sounding · Meeting · silent".to_owned()));
    world.menu(MenuAction::Stop);
    world.until("closed", |world| world.engine.active.is_none() && !world.engine.stopping());
    let meta = world.meta(&folder);
    assert_eq!((meta["state"].as_str(), meta["duration_s"].as_i64()), (Some("recorded"), Some(120)));
    assert_eq!(world.engine.machine.phase, Phase::Ignored);
    let seen = world.seen.borrow();
    assert!(seen.notifications.iter().any(|notice| notice.title == "Recording finished: Retro"));
}

#[test]
fn a_short_or_discarded_recording_leaves_nothing_behind() {
    let mut world = World::new(quick());
    *world.recorder.seconds.lock().unwrap() = 3.0;
    for discard in [false, true] {
        world.menu(MenuAction::Record { with_screen: Some(false) });
        world.until("capturing", |world| world.engine.active.as_ref().is_some_and(|active| active.capturing));
        world.menu(if discard { MenuAction::Discard } else { MenuAction::Stop });
        world.until("closed", |world| !world.engine.flow.busy(world.engine.active.is_some()));
        assert!(world.engine.notebook.is_none());
    }
    let titles: Vec<String> = world.seen.borrow().notifications.iter().map(|n| n.title.clone()).collect();
    assert_eq!(titles, ["Recording too short", "Recording discarded"]);
}

#[test]
fn notes_survive_a_discarded_recording() {
    let mut world = World::new(quick());
    world.menu(MenuAction::Record { with_screen: Some(true) });
    world.until("capturing", |world| world.engine.active.as_ref().is_some_and(|active| active.capturing));
    assert!(world.engine.last_incident.starts_with("Screen recording does not start"));
    let opened = world.call("notes.read", json!({}));
    let generation = opened["ok"]["generation"].clone();
    world.call("notes.write", json!({"generation": generation, "text": "Keep this"}));
    world.menu(MenuAction::Discard);
    world.until("closed", |world| world.engine.active.is_none() && !world.engine.stopping());
    world.until("converted", |world| world.meta(&world.meetings()[0])["kind"] == "notes");
    let folder = world.meetings()[0].clone();
    assert_eq!(fs::read_to_string(folder.join("notes.md")).unwrap(), "Keep this");
    assert!(!folder.join("me.wav").exists());
    assert!(world.engine.notebook.as_ref().unwrap().loose);
}

#[test]
fn a_capture_that_does_not_start_is_explained() {
    let mut world = World::new(quick());
    *world.recorder.refuses.lock().unwrap() = true;
    world.menu(MenuAction::Record { with_screen: None });
    world.until("failed", |world| !world.engine.last_error.is_empty());
    assert_eq!(world.engine.last_error, "I could not record: no sound server");
    assert!(world.meetings().is_empty() && world.engine.can_record());
}

#[test]
fn the_event_of_a_recording_can_be_changed() {
    let mut world = World::new(quick());
    world.engine.agenda.events = vec![event("a", "Budget review", -1), event("b", "Retro", 3)];
    world.menu(MenuAction::Record { with_screen: Some(false) });
    world.until("capturing", |world| world.engine.active.as_ref().is_some_and(|active| active.capturing));
    let folder = world.meetings()[0].clone();
    assert_eq!(world.meta(&folder)["title"], "Budget review");
    world.menu(MenuAction::ChangeEvent(1));
    world
        .until("changed", |world| world.engine.active.as_ref().is_some_and(|active| active.title == "Retro"));
    assert_eq!(world.meta(&folder)["event"]["id"], "b");
    world.menu(MenuAction::ChangeEvent(9));
    world.until("no event", |world| world.engine.machine.recording_event.is_none());
    assert!(world.meta(&folder).get("event").is_none());
    let seen = world.seen.borrow();
    let change = seen.tray.as_ref().unwrap().entries.iter().find_map(|entry| match entry {
        Entry::Submenu { label, entries } if label == "Change the event" => Some(entries.len()),
        _ => None,
    });
    assert_eq!(change, Some(3));
}

#[test]
fn quitting_closes_the_recording_first() {
    let mut world = World::new(quick());
    world.menu(MenuAction::Record { with_screen: Some(false) });
    world.until("capturing", |world| world.engine.active.as_ref().is_some_and(|active| active.capturing));
    world.menu(MenuAction::Quit);
    assert!(!world.engine.finished);
    world.until("finished", |world| world.engine.finished);
    assert_eq!(world.meta(&world.meetings()[0])["state"], "recorded");
    assert!(world.seen.borrow().closed);
}

#[test]
fn a_browser_with_the_microphone_needs_another_clue() {
    let mut world = World::new(quick());
    world.microphone(&["firefox"]);
    world.engine.tick(Local::now());
    assert_eq!(world.engine.machine.phase, Phase::Free);
    world.engine.agenda.events = vec![event("a", "Budget review", -1)];
    world.engine.tick(Local::now());
    assert_eq!(world.engine.machine.phase, Phase::Candidate);
}

#[test]
fn detection_can_be_paused_for_an_hour() {
    let mut world = World::new(quick());
    world.menu(MenuAction::Pause);
    world.microphone(&["zoom"]);
    assert_eq!(world.engine.machine.phase, Phase::Free);
    assert!(world.labels().contains(&"Resume detection".to_owned()));
    world.engine.paused_until = Some(Local::now() - TimeDelta::seconds(1));
    world.engine.tick(Local::now());
    assert_eq!(world.engine.machine.phase, Phase::Candidate);
}

#[test]
fn the_notes_close_before_a_discarded_recording_is_deleted() {
    let mut world = World::new(quick());
    world.menu(MenuAction::Record { with_screen: Some(false) });
    world.capturing();
    assert!(world.engine.notebook.is_some());
    world.menu(MenuAction::Discard);
    world.until("notes closed", |world| world.engine.notebook.is_none());
    assert!(world.engine.flow.busy(false), "the folder was deleted with the notes still open");
    world.until("closed", |world| !world.engine.flow.busy(false));
    assert!(world.meetings().is_empty());
}

#[test]
fn a_recording_that_waits_for_the_previous_one_keeps_its_app() {
    let mut world = World::new(quick());
    ask(&mut world);
    world.menu(MenuAction::Record { with_screen: Some(false) });
    world.capturing();
    world.menu(MenuAction::Stop);
    world.menu(MenuAction::Record { with_screen: Some(false) });
    world.engine.machine.app = None;
    world.until("the second recording", |world| world.recorder.requests.lock().unwrap().len() == 2);
    let request = world.recorder.requests.lock().unwrap()[1].clone();
    assert_eq!(request.app.map(|app| app.name).as_deref(), Some("Zoom"));
    assert_eq!(world.engine.machine.app.as_deref(), Some("Zoom"));
}

#[test]
fn a_recording_without_the_pipeline_says_that_nobody_transcribes_it() {
    let mut world = World::new(quick());
    world.menu(MenuAction::Record { with_screen: Some(false) });
    world.capturing();
    world.menu(MenuAction::Stop);
    world.until("announced", |world| !world.seen.borrow().notifications.is_empty());
    let body = world.seen.borrow().notifications[0].body.clone();
    assert!(body.starts_with("2 min · ") && body.contains("Settings › Permissions"), "{body}");
    assert!(!body.contains("Transcribing"), "{body}");
}

#[test]
fn the_screen_is_not_offered_where_it_cannot_be_recorded() {
    let mut world = World::new(quick());
    world.seen.borrow_mut().screen_missing = true;
    world.call("window.ready", json!({"window": "main"}));
    world.call("preferences.set", json!({"with_screen": true}));
    let enabled = |world: &World, wanted: &str| {
        let seen = world.seen.borrow();
        seen.tray.as_ref().unwrap().entries.iter().find_map(|entry| match entry {
            Entry::Action { label, enabled, .. } if label == wanted => Some(*enabled),
            _ => None,
        })
    };
    assert_eq!(enabled(&world, "Record now"), Some(true));
    assert_eq!(enabled(&world, "Record now with the screen"), Some(false));
    ask(&mut world);
    world.engine.publish();
    assert_eq!(enabled(&world, "Record this meeting"), Some(true));
    assert_eq!(enabled(&world, "Record with the screen"), Some(false));
    let actions: Vec<String> =
        world.seen.borrow().notifications[0].actions.iter().map(|(name, _)| name.clone()).collect();
    assert_eq!(actions, ["record", "ignore"]);
    world.menu(MenuAction::Record { with_screen: None });
    world.capturing();
    assert!(world.engine.last_incident.is_empty(), "{}", world.engine.last_incident);
}
