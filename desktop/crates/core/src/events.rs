use crate::{names, text};
use chrono::{DateTime, Local, TimeDelta};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use std::collections::BTreeSet;
use std::sync::LazyLock;

const LONGEST_MEETING: TimeDelta = TimeDelta::hours(6);
const END_SLACK: TimeDelta = TimeDelta::minutes(5);
const MOST_EVENTS: usize = 50;
const MOST_PARTICIPANTS: usize = 100;
const LONGEST_TITLE: usize = 300;
static VIDEO_HOSTS: LazyLock<Vec<String>> =
    LazyLock::new(|| include_str!("video_hosts.txt").lines().map(str::to_owned).collect());

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct Attendee {
    pub name: String,
    pub email: Option<String>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Event {
    pub id: String,
    pub title: String,
    pub start: DateTime<Local>,
    pub end: DateTime<Local>,
    pub calendar: String,
    pub organizer: Option<String>,
    pub attendees: Vec<Attendee>,
    pub declined: bool,
    pub video_link: Option<String>,
}

impl Event {
    pub fn participants(&self) -> Vec<String> {
        self.attendees.iter().map(|attendee| attendee.name.clone()).collect()
    }

    pub fn json(&self) -> Value {
        let mut event = json!({
            "id": self.id,
            "title": self.title,
            "start": names::iso(&self.start),
            "end": names::iso(&self.end),
            "participants": self.participants(),
            "calendar": self.calendar,
            "attendees": self.attendees,
        });
        for (key, value) in [("organizer", &self.organizer), ("url", &self.video_link)] {
            if let Some(value) = value {
                event[key] = json!(value);
            }
        }
        event
    }

    pub fn label(&self) -> String {
        format!("{}–{} · {}", time(self.start), time(self.end), self.title)
    }

    fn is_ignored(&self, ignored: &[String]) -> bool {
        let calendar = self.calendar.to_lowercase();
        ignored.iter().any(|name| calendar.contains(&name.to_lowercase()))
    }
}

pub fn time(moment: DateTime<Local>) -> String {
    moment.format("%H:%M").to_string()
}

pub fn video_link(text: &str) -> Option<String> {
    let mut rest = text;
    while let Some(position) = rest.find("http") {
        rest = &rest[position..];
        let end = rest
            .find(|letter: char| letter.is_whitespace() || "<>\"')".contains(letter))
            .unwrap_or(rest.len());
        let link = &rest[..end];
        let lowered = link.to_lowercase();
        if lowered.starts_with("https://") && VIDEO_HOSTS.iter().any(|host| lowered.contains(host)) {
            return Some(link.to_owned());
        }
        rest = &rest[end.max(4)..];
    }
    None
}

#[derive(Clone, Copy)]
pub struct Search<'a> {
    pub now: DateTime<Local>,
    pub since: Option<DateTime<Local>>,
    pub margin_minutes: f64,
    pub ignored: &'a [String],
    pub app: Option<&'a str>,
}

impl Search<'_> {
    fn margin(&self) -> TimeDelta {
        TimeDelta::seconds((self.margin_minutes * 60.0) as i64)
    }
}

pub fn candidates(events: &[Event], search: &Search) -> Vec<Event> {
    let margin = search.margin();
    let from = search.since.unwrap_or(search.now);
    let mut ranked: Vec<(f64, &Event)> = events
        .iter()
        .filter(|event| !event.is_ignored(search.ignored) && event.end - event.start <= LONGEST_MEETING)
        .filter(|event| event.start - margin <= search.now && from <= event.end + margin / 2)
        .map(|event| (score(event, from, search.app), event))
        .collect();
    ranked.sort_by(|(left, one), (right, other)| {
        right.total_cmp(left).then(one.start.cmp(&other.start)).then(one.id.cmp(&other.id))
    });
    let mut seen = BTreeSet::new();
    ranked
        .into_iter()
        .filter(|(_, event)| seen.insert(event.id.clone()))
        .map(|(_, event)| event.clone())
        .collect()
}

fn score(event: &Event, from: DateTime<Local>, app: Option<&str>) -> f64 {
    let mut points = -(event.start - from).as_seconds_f64().abs() / 60.0;
    if let Some(link) = &event.video_link {
        points += 100.0;
        if app.is_some_and(|app| link.to_lowercase().contains(&app.to_lowercase())) {
            points += 50.0;
        }
    }
    if event.start <= from && from <= event.end {
        points += 30.0;
    }
    points
}

pub fn started_while_recording(
    events: &[Event],
    search: &Search,
    skipped: &BTreeSet<String>,
    recording_start: DateTime<Local>,
) -> Option<Event> {
    let margin = search.margin();
    events
        .iter()
        .filter(|event| !event.is_ignored(search.ignored) && event.end - event.start <= LONGEST_MEETING)
        .filter(|event| !event.declined && event.video_link.is_some() && !skipped.contains(&event.id))
        .filter(|event| {
            event.start > recording_start && event.start - margin <= search.now && search.now <= event.end
        })
        .min_by_key(|event| (event.start - search.now).abs())
        .cloned()
}

pub fn change(
    recorded: Option<&Event>,
    now: Option<&Event>,
    recording_start: DateTime<Local>,
) -> Option<String> {
    let new = now.filter(|new| recorded.is_none_or(|old| old.id != new.id) && new.start > recording_start)?;
    if recorded.is_some_and(|old| old.end > new.start + END_SLACK) {
        return None;
    }
    let from = recorded.map_or_else(|| "no event".to_owned(), |old| format!("“{}”", old.title));
    Some(format!("the calendar moves from {from} to “{}” ({})", new.title, new.id))
}

pub fn untitled(app: Option<&str>, start: DateTime<Local>) -> String {
    format!("{} {}", app.map_or_else(|| text!("Meeting"), str::to_owned), time(start))
}

pub fn of_the_day(events: &[Event], now: DateTime<Local>, ignored: &[String]) -> Vec<Event> {
    let today = now.date_naive();
    let mut found: Vec<Event> = events
        .iter()
        .filter(|event| {
            event.end > event.start && event.start.date_naive() == today && !event.is_ignored(ignored)
        })
        .cloned()
        .collect();
    found.sort_by_key(|event| event.start);
    found
}

pub fn agenda(events: &[Event], now: DateTime<Local>, ignored: &[String]) -> Value {
    let events: Vec<Value> = of_the_day(events, now, ignored)
        .iter()
        .take(MOST_EVENTS)
        .map(|event| {
            json!({
                "title": event.title.chars().take(LONGEST_TITLE).collect::<String>(),
                "start": names::iso(&event.start),
                "end": names::iso(&event.end),
                "participants": invited(event).into_iter().take(MOST_PARTICIPANTS).collect::<Vec<_>>(),
            })
        })
        .collect();
    json!({"date": now.format("%Y-%m-%d").to_string(), "generated_at": names::iso(&now), "events": events})
}

pub fn invited(event: &Event) -> Vec<String> {
    let mut people = Vec::new();
    for attendee in &event.attendees {
        people.push(attendee.name.clone());
        people.extend(attendee.email.clone().filter(|email| *email != attendee.name));
    }
    people
}
