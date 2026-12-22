use crate::checks;
use crate::desktop::Facts;
use crate::engine::Engine;
use crate::question;
use chrono::Local;
use serde_json::Value;
use std::path::Path;
use tacito_core::detection::Phase;
use tacito_core::events::{self, Event};
use tacito_core::text;

const MOST_RECENT: usize = 8;
const SOUNDING: f32 = 0.01;

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum MenuAction {
    OpenMain,
    Stop,
    Discard,
    Record { with_screen: Option<bool> },
    Ignore,
    ChooseEvent(usize),
    ChangeEvent(usize),
    Notes,
    NewNote,
    Search,
    Meeting(String),
    MeetingsFolder,
    TranscribePending,
    Pause,
    LoginItem,
    Permissions,
    Configuration,
    Log,
    Quit,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Entry {
    Separator,
    Info(String),
    Action { label: String, action: MenuAction, enabled: bool, checked: Option<bool> },
    Submenu { label: String, entries: Vec<Entry> },
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Icon {
    Idle,
    Recording,
    Asking,
    Busy,
    Paused,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Tray {
    pub icon: Icon,
    pub text: String,
    pub entries: Vec<Entry>,
}

fn action(label: String, action: MenuAction) -> Entry {
    Entry::Action { label, action, enabled: true, checked: None }
}

pub fn duration(seconds: f64) -> String {
    let total = seconds.max(0.0) as u64;
    let (hours, minutes, seconds) = (total / 3600, total % 3600 / 60, total % 60);
    if hours > 0 { format!("{hours}:{minutes:02}:{seconds:02}") } else { format!("{minutes}:{seconds:02}") }
}

pub fn build(engine: &Engine) -> Tray {
    let recording = engine.active.as_ref().filter(|active| active.capturing);
    let mut text = recording.map(|active| duration(active.seconds())).unwrap_or_default();
    if let Some(remaining) = remaining(engine) {
        text.push_str(&text!(" · stopping in %lld s", remaining));
    }
    let facts = engine.desktop.facts();
    let mut entries = vec![action(text!("Open Tácito…"), MenuAction::OpenMain), Entry::Separator];
    entries.extend(status(engine));
    entries.push(Entry::Separator);
    entries.extend(recording_entries(engine, &facts));
    entries.extend(notes_entries(engine));
    entries.push(Entry::Separator);
    entries.extend(meetings_entries(engine));
    entries.push(Entry::Separator);
    entries.extend(settings_entries(engine, &facts));
    entries.extend([Entry::Separator, action(text!("Quit"), MenuAction::Quit)]);
    Tray { icon: icon(engine), text, entries }
}

fn icon(engine: &Engine) -> Icon {
    if engine.active.is_some() {
        Icon::Recording
    } else if engine.machine.phase == Phase::Asking {
        Icon::Asking
    } else if engine.queue.current().is_some() {
        Icon::Busy
    } else if engine.paused_until.is_some() {
        Icon::Paused
    } else {
        Icon::Idle
    }
}

pub fn remaining(engine: &Engine) -> Option<i64> {
    let active = engine.active.is_some();
    engine.machine.seconds_until_stop(Local::now()).filter(|_| active).map(|seconds| seconds.ceil() as i64)
}

fn status(engine: &Engine) -> Vec<Entry> {
    let mut lines = vec![phase_text(engine)];
    if let Some(remaining) = remaining(engine) {
        lines.push(text!("The meeting seems to be over · stopping in %lld s", remaining));
    }
    if engine.active.is_some() {
        let (me, others) = engine.recorder.levels();
        let heard = |level: f32| if level > SOUNDING { text!("✓ sounding") } else { text!("· silent") };
        lines.push(text!("Mic %@ · Meeting %@", heard(me), heard(others)));
    }
    if !engine.last_incident.is_empty() {
        lines.push(format!("↻ {}", engine.last_incident));
    }
    if !engine.last_error.is_empty() {
        lines.push(format!("⚠ {}", engine.last_error));
    }
    if let Some(problem) = &engine.sound_problem {
        lines.push(text!("⚠ System audio: %@", problem));
    }
    lines.into_iter().map(Entry::Info).collect()
}

fn phase_text(engine: &Engine) -> String {
    let app = engine.machine.app.as_deref().unwrap_or("?");
    if let Some(active) = &engine.active {
        return text!("Recording: %@", &active.title);
    }
    match (engine.machine.phase, engine.paused_until) {
        (Phase::Asking, _) => text!("Meeting detected in %@: record?", app),
        (Phase::Ignored, _) => text!("Meeting ignored (%@)", app),
        (Phase::Candidate, _) => text!("Possible meeting in %@…", app),
        (_, Some(until)) => text!("Detection paused until %@", events::time(until)),
        _ => text!("Waiting for meetings"),
    }
}

fn event_menu(label: String, events: &[Event], chosen: usize, pick: fn(usize) -> MenuAction) -> Entry {
    let entries = question::choices(events).into_iter().enumerate().map(|(index, label)| Entry::Action {
        label,
        action: pick(index),
        enabled: true,
        checked: Some(index == chosen),
    });
    Entry::Submenu { label, entries: entries.collect() }
}

fn recording_entries(engine: &Engine, facts: &Facts) -> Vec<Entry> {
    if let Some(active) = &engine.active {
        let mut entries = vec![
            action(text!("Stop and transcribe"), MenuAction::Stop),
            action(text!("Discard this recording"), MenuAction::Discard),
        ];
        if active.with_screen {
            entries.push(Entry::Info(text!("Also recording the screen")));
        }
        let events = engine.recording_events();
        let chosen = question::position(&events, engine.machine.recording_event.as_ref());
        entries.push(event_menu(text!("Change the event"), &events, chosen, MenuAction::ChangeEvent));
        return entries;
    }
    let records_screen = checks::screen_works(facts);
    let record = |label: String, with_screen: Option<bool>| Entry::Action {
        label,
        action: MenuAction::Record { with_screen },
        enabled: engine.can_record() && (records_screen || with_screen != Some(true)),
        checked: None,
    };
    if engine.machine.phase != Phase::Asking {
        return vec![
            record(text!("Record now"), Some(false)),
            record(text!("Record now with the screen"), Some(true)),
        ];
    }
    let screen = engine.preferences.get().with_screen && records_screen;
    let suffix = if screen { text!(" (audio + screen)") } else { String::new() };
    let other = if screen { text!("Record audio only") } else { text!("Record with the screen") };
    let mut entries = vec![
        record(text!("Record this meeting") + &suffix, None),
        record(other, Some(!screen)),
        action(text!("Ignore this meeting"), MenuAction::Ignore),
    ];
    if engine.question.asked {
        let chosen = question::position(&engine.question.events, engine.question.chosen.as_ref());
        entries.push(event_menu(
            text!("Calendar event"),
            &engine.question.events,
            chosen,
            MenuAction::ChooseEvent,
        ));
    }
    entries
}

fn notes_entries(engine: &Engine) -> Vec<Entry> {
    let has_notes = engine.notebook.is_some();
    if engine.active.is_some() {
        return vec![action(text!("Notes for this meeting"), MenuAction::Notes)];
    }
    if !has_notes {
        return vec![action(text!("New note"), MenuAction::NewNote)];
    }
    vec![action(text!("Show the notes"), MenuAction::Notes), action(text!("New note"), MenuAction::NewNote)]
}

fn meetings_entries(engine: &Engine) -> Vec<Entry> {
    let text_of =
        |meeting: &Value, key: &str| meeting.get(key).and_then(Value::as_str).unwrap_or_default().to_owned();
    let recent = engine.recent.as_array().into_iter().flatten().take(MOST_RECENT);
    let mut recent: Vec<Entry> = recent
        .map(|meeting| {
            let date: String = text_of(meeting, "date").replace('T', " ").chars().take(16).collect();
            let folder = text_of(meeting, "folder");
            action(format!("{date} · {}", text_of(meeting, "title")), MenuAction::Meeting(folder))
        })
        .collect();
    if recent.is_empty() {
        recent.push(Entry::Info(text!("(none yet)")));
    }
    let mut entries = vec![
        action(text!("Search meetings…"), MenuAction::Search),
        Entry::Submenu { label: text!("Recent meetings"), entries: recent },
        action(text!("Open meetings folder"), MenuAction::MeetingsFolder),
    ];
    if engine.queue.current().is_some() {
        entries.push(Entry::Info(text!("Transcribing… (%lld in the queue)", engine.queue.pending() as i64)));
    }
    entries.push(action(text!("Transcribe pending"), MenuAction::TranscribePending));
    entries
}

fn settings_entries(engine: &Engine, facts: &Facts) -> Vec<Entry> {
    let paused = engine.paused_until.is_some();
    let pause = if paused { text!("Resume detection") } else { text!("Pause detection for 1 h") };
    let login = facts.login_item;
    vec![
        action(pause, MenuAction::Pause),
        Entry::Action {
            label: text!("Open at login"),
            action: MenuAction::LoginItem,
            enabled: login.is_some(),
            checked: Some(login.unwrap_or(false)),
        },
        action(text!("Permissions…"), MenuAction::Permissions),
        action(text!("Edit configuration…"), MenuAction::Configuration),
        action(text!("View log"), MenuAction::Log),
    ]
}

pub fn is_meeting_folder(folder: &Path) -> bool {
    folder.join(tacito_core::meeting_files::META).exists()
}
