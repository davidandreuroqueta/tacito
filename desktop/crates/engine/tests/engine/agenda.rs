use crate::support::World;
use chrono::{TimeDelta, Utc};
use serde_json::{Value, json};
use std::fs;
use std::time::{Duration, Instant};

fn opened() -> World {
    let mut world = World::new(json!({}));
    world.call("window.ready", json!({"window": "main"}));
    world
}

fn calendar_file(world: &World, title: &str) -> String {
    let stamp =
        |minutes: i64| (Utc::now() + TimeDelta::minutes(minutes)).format("%Y%m%dT%H%M%SZ").to_string();
    let path = world.home.path().join("team.ics");
    let lines = [
        "BEGIN:VCALENDAR".into(),
        "VERSION:2.0".into(),
        "BEGIN:VEVENT".into(),
        "UID:1".into(),
        format!("DTSTART:{}", stamp(10)),
        format!("DTEND:{}", stamp(40)),
        format!("SUMMARY:{title}"),
        "END:VEVENT".into(),
        "END:VCALENDAR".into(),
    ];
    fs::write(&path, lines.join("\r\n")).unwrap();
    path.display().to_string()
}

fn agenda(world: &World) -> Value {
    let file = world.home.path().join("config").join("today-agenda.json");
    serde_json::from_slice(&fs::read(file).unwrap()).unwrap()
}

fn permission(world: &World) -> Value {
    let rows = world.engine.checks();
    rows.as_array().unwrap().iter().find(|row| row["id"] == "calendar").unwrap()["state"].clone()
}

#[test]
fn a_calendar_file_is_added_read_again_and_removed() {
    let mut world = opened();
    assert_eq!(permission(&world), "undecided");
    let address = calendar_file(&world, "Budget review");
    let added = world.call("calendar.add", json!({"kind": "file", "name": "", "address": address}));
    assert_eq!(added["ok"], Value::Null, "{added}");
    assert_eq!(world.engine.agenda.sources[0].name, "team");
    assert_eq!(world.engine.agenda.upcoming(&[])[0].title, "Budget review");
    assert!(world.engine.agenda.upcoming(&["TEAM".into()]).is_empty());
    assert_eq!(permission(&world), "allowed");
    assert_eq!(world.engine.state()["upcoming"][0]["title"], "Budget review");
    assert!(agenda(&world).to_string().contains("Budget review"));

    calendar_file(&world, "Moved review");
    world.call("calendar.refresh", json!({}));
    world.until("read again", |world| world.engine.agenda.events[0].title == "Moved review");
    assert!(world.engine.agenda.next_review().is_some());

    fs::remove_file(&address).unwrap();
    world.call("calendar.refresh", json!({}));
    world.until("the problem", |world| !world.engine.agenda.problems.is_empty());
    assert_eq!(permission(&world), "denied");
    assert_eq!(world.engine.agenda.events.len(), 1);

    let id = world.engine.agenda.sources[0].id.clone();
    world.call("calendar.remove", json!({"id": id}));
    assert!(world.engine.agenda.events.is_empty());
    assert_eq!(world.engine.calendars_json(), json!([]));
    assert!(world.engine.agenda.next_review().is_none());
}

#[test]
fn calendars_survive_a_restart_and_keep_their_secrets_out_of_the_file() {
    let mut world = opened();
    let stored = world.home.path().join("config").join("calendars.json");
    let address = calendar_file(&world, "Budget review");
    world.call("calendar.add", json!({"kind": "file", "name": "Work", "address": address}));
    let text = fs::read_to_string(&stored).unwrap();
    assert!(text.contains("\"version\": 1") && text.contains("Work") && !text.contains("secret"));
    let again = world.restart();
    assert_eq!(again.engine.agenda.sources[0].name, "Work");
}

#[test]
fn an_address_that_is_missing_or_does_not_answer_is_not_kept() {
    let mut world = opened();
    for given in [json!({"kind": "link"}), json!({"kind": "other", "address": "x"}), json!({})] {
        assert_eq!(world.call("calendar.add", given)["error"], "That address is not valid");
    }
    let absent = world.call("calendar.add", json!({"kind": "file", "address": "/missing/team.ics"}));
    assert!(absent["error"].as_str().unwrap().starts_with("I cannot read"), "{absent}");
    let closed = "http://127.0.0.1:9/team.ics";
    let refused = world.call("calendar.add", json!({"kind": "link", "secret": closed}));
    assert!(refused["error"].is_string(), "{refused}");
    let found = world.call("calendar.find", json!({"address": "http://127.0.0.1:9/", "user": "sam"}));
    assert!(found["error"].is_string(), "{found}");
    assert!(world.engine.agenda.sources.is_empty() && world.secrets.0.lock().unwrap().is_empty());
}

#[test]
fn a_calendar_that_is_not_used_does_not_keep_the_app_awake() {
    let mut world = opened();
    let address = calendar_file(&world, "Budget review");
    world.call("calendar.add", json!({"kind": "file", "address": address}));
    let reading = Instant::now() + Duration::from_secs(16 * 60);
    assert!(world.engine.next_wake() < reading);
    world.engine.config.use_calendar = false;
    assert!(world.engine.next_wake() > reading);
}
