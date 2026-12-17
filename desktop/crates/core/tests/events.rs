use chrono::{DateTime, Local, TimeDelta, TimeZone};
use serde_json::json;
use std::collections::BTreeSet;
use tacito_core::events::{self, Attendee, Event, Search};

fn noon() -> DateTime<Local> {
    Local.with_ymd_and_hms(2026, 12, 2, 12, 0, 0).unwrap()
}

fn minutes(count: i64) -> DateTime<Local> {
    noon() + TimeDelta::minutes(count)
}

fn event(id: &str, start: i64, end: i64) -> Event {
    Event {
        id: id.into(),
        title: format!("Meeting {id}"),
        start: minutes(start),
        end: minutes(end),
        calendar: "Work".into(),
        organizer: Some("Alice Martin".into()),
        attendees: vec![Attendee { name: "Bob Chen".into(), email: Some("bob@globex.example".into()) }],
        declined: false,
        video_link: None,
    }
}

fn linked(id: &str, start: i64, end: i64, link: &str) -> Event {
    Event { video_link: Some(link.into()), ..event(id, start, end) }
}

fn search<'a>(ignored: &'a [String], app: Option<&'a str>) -> Search<'a> {
    Search { now: noon(), since: None, margin_minutes: 10.0, ignored, app }
}

fn ids(events: &[Event]) -> Vec<&str> {
    events.iter().map(|event| event.id.as_str()).collect()
}

#[test]
fn the_meeting_with_a_link_of_the_app_comes_first() {
    let all = [
        event("plain", -5, 30),
        linked("zoom", 0, 30, "https://zoom.us/j/1"),
        linked("teams", 5, 30, "https://teams.microsoft.com/l/1"),
        event("far", 60, 90),
        event("day", -300, 300),
        event("plain", -5, 30),
    ];
    let found = events::candidates(&all, &search(&[], Some("Teams")));
    assert_eq!(ids(&found), ["teams", "zoom", "plain"]);
}

#[test]
fn ignored_calendars_are_left_out() {
    let birthday = Event { calendar: "Birthdays".into(), ..event("cake", 0, 30) };
    let ignored = ["birthdays".to_owned()];
    assert!(events::candidates(std::slice::from_ref(&birthday), &search(&ignored, None)).is_empty());
    assert!(events::of_the_day(&[birthday], noon(), &ignored).is_empty());
}

#[test]
fn a_meeting_that_starts_during_the_recording_is_offered_once() {
    let next = linked("next", 2, 30, "https://zoom.us/j/1");
    let skipped = BTreeSet::from(["next".to_owned()]);
    let started = |events: &[Event], skipped: &BTreeSet<String>| {
        events::started_while_recording(events, &search(&[], None), skipped, minutes(-30))
            .map(|event| event.id)
    };
    assert_eq!(started(std::slice::from_ref(&next), &BTreeSet::new()).as_deref(), Some("next"));
    assert_eq!(started(std::slice::from_ref(&next), &skipped), None);
    assert_eq!(started(&[Event { declined: true, ..next.clone() }], &BTreeSet::new()), None);
    assert_eq!(started(&[event("no-link", 2, 30)], &BTreeSet::new()), None);
}

#[test]
fn only_links_of_meeting_services_count() {
    let text = "Join <https://example.com/x> or (https://Meet.Google.com/abc-defg), http://zoom.us/j/2";
    assert_eq!(events::video_link(text).as_deref(), Some("https://Meet.Google.com/abc-defg"));
    assert_eq!(events::video_link("http https://example.com"), None);
    assert_eq!(events::video_link(""), None);
}

#[test]
fn the_agenda_follows_the_contract() {
    let yesterday = event("old", -1440, -1410);
    let agenda = events::agenda(&[event("b", 60, 90), event("a", 0, 30), yesterday], noon(), &[]);
    assert_eq!(agenda["date"], "2026-12-02");
    assert_eq!(agenda["events"][0]["title"], "Meeting a");
    assert_eq!(agenda["events"][0]["participants"], json!(["Bob Chen", "bob@globex.example"]));
    assert_eq!(agenda["events"].as_array().unwrap().len(), 2);
}

#[test]
fn the_event_of_a_recording_keeps_its_people() {
    let saved = linked("teams", 0, 30, "https://teams.microsoft.com/l/1").json();
    assert_eq!(saved["participants"], json!(["Bob Chen"]));
    assert_eq!(saved["attendees"][0]["email"], "bob@globex.example");
    assert_eq!(saved["organizer"], "Alice Martin");
    assert_eq!(saved["url"], "https://teams.microsoft.com/l/1");
    assert!(event("plain", 0, 30).json().get("url").is_none());
}

#[test]
fn an_event_is_shown_with_its_hours() {
    assert_eq!(event("a", 0, 30).label(), "12:00–12:30 · Meeting a");
    assert_eq!(events::untitled(Some("Teams"), noon()), "Teams 12:00");
    assert!(events::untitled(None, noon()).ends_with(" 12:00"));
}
