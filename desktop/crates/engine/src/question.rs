use crate::checks;
use crate::desktop::{Notification, WindowSight};
use crate::engine::{Engine, PROMPT};
use chrono::{DateTime, Local};
use serde_json::{Value, json};
use std::collections::BTreeSet;
use tacito_core::config::PromptMode;
use tacito_core::detection::{Action, Observation, Phase, StopReason};
use tacito_core::events::{self, Event, Search};
use tacito_core::{log, text};

pub const NOTIFICATION: &str = "question";

#[derive(Debug, Default)]
pub struct Question {
    pub app: String,
    pub events: Vec<Event>,
    pub chosen: Option<Event>,
    pub asked: bool,
    picked: bool,
}

impl Question {
    fn dismissed(&self) -> BTreeSet<String> {
        if !self.picked {
            return BTreeSet::new();
        }
        let chosen = self.chosen.as_ref().map(|event| &event.id);
        self.events.iter().map(|event| event.id.clone()).filter(|id| Some(id) != chosen).collect()
    }

    fn line(&self) -> String {
        match &self.chosen {
            Some(event) => format!("{} · {}", self.app, event.title),
            None => self.app.clone(),
        }
    }

    fn detail(&self) -> String {
        let Some(event) = &self.chosen else { return text!("Nothing is recorded until you press Record.") };
        let hours = format!("{}–{}", events::time(event.start), events::time(event.end));
        match event.attendees.len() {
            0 => hours,
            people => hours + &text!(" · %lld participants", people as i64),
        }
    }

    pub fn json(&self) -> Value {
        if !self.asked {
            return Value::Null;
        }
        json!({
            "app": self.app,
            "line": self.line(),
            "detail": self.detail(),
            "choices": choices(&self.events),
            "chosen": position(&self.events, self.chosen.as_ref()),
        })
    }
}

pub fn choices(events: &[Event]) -> Vec<String> {
    events.iter().map(Event::label).chain([text!("Another call (no calendar event)")]).collect()
}

pub fn position(events: &[Event], current: Option<&Event>) -> usize {
    current.and_then(|current| events.iter().position(|event| event.id == current.id)).unwrap_or(events.len())
}

impl Engine {
    pub fn apps_with_microphone(&self) -> BTreeSet<String> {
        self.microphones
            .iter()
            .filter_map(|user| self.config.app_running_as(&user.programs))
            .map(|app| app.name.clone())
            .collect()
    }

    pub fn candidates(&self, app: Option<&str>, since: Option<DateTime<Local>>) -> Vec<Event> {
        if !self.config.use_calendar {
            return Vec::new();
        }
        let search = Search { since, app, ..self.search() };
        events::candidates(&self.agenda.events, &search)
    }

    fn search(&self) -> Search<'_> {
        Search {
            now: Local::now(),
            since: None,
            margin_minutes: self.config.calendar_margin_min,
            ignored: &self.config.ignored_calendars,
            app: None,
        }
    }

    fn observe(&self) -> Observation {
        let with_microphone = self.apps_with_microphone();
        let browsers: BTreeSet<String> =
            self.config.apps.iter().filter(|app| app.browser).map(|app| app.name.clone()).collect();
        let released = self.machine.app.as_ref().is_some_and(|app| !with_microphone.contains(app));
        let running = if released { self.running_apps() } else { BTreeSet::new() };
        let browser_meeting = with_microphone.intersection(&browsers).next().is_some()
            && (self.candidates(None, None).first().is_some_and(|event| event.video_link.is_some())
                || self.desktop.meeting_window() != WindowSight::Nothing);
        Observation {
            with_microphone,
            running,
            browsers,
            browser_meeting,
            event: self.new_event_while_recording(),
        }
    }

    fn running_apps(&self) -> BTreeSet<String> {
        let programs: Vec<String> = self.desktop.running_programs().into_iter().collect();
        self.config
            .apps
            .iter()
            .filter(|app| programs.iter().any(|program| app.runs_as(program)))
            .map(|app| app.name.clone())
            .collect()
    }

    fn new_event_while_recording(&self) -> Option<Event> {
        let recording = self.machine.phase == Phase::Recording && self.machine.app.is_some();
        let start = self.machine.recording_start.filter(|_| recording && self.config.use_calendar)?;
        let skipped = self.machine.events_to_skip();
        events::started_while_recording(&self.agenda.events, &self.search(), &skipped, start)
    }

    pub fn detect(&mut self, now: DateTime<Local>) {
        let before = self.machine.phase;
        if self.paused_until.is_some() && !matches!(before, Phase::Recording | Phase::Asking) {
            return;
        }
        let was_ending = self.machine.seconds_until_stop(now).is_some();
        let observation = self.observe();
        for action in self.machine.tick(&observation, now) {
            match action {
                Action::Ask(app) => self.ask(&app),
                Action::WithdrawQuestion => {
                    log!("question withdrawn: the call ended unanswered");
                    self.withdraw_question();
                    self.question = Question::default();
                    self.flow.withdraw_pending();
                }
                Action::Stop(reason) => {
                    if reason == StopReason::MeetingChanged {
                        log!("meeting change: {}", self.machine.last_change.as_deref().unwrap_or("?"));
                    }
                    self.stop(reason, false);
                }
            }
        }
        if before == Phase::Free && self.machine.phase == Phase::Candidate {
            self.reload_config();
            self.refresh_stale_calendars();
        }
        if self.machine.phase == Phase::Recording {
            self.log_countdown(was_ending, now);
        }
    }

    fn log_countdown(&self, was_ending: bool, now: DateTime<Local>) {
        let app = self.machine.app.as_deref().unwrap_or("?");
        match (was_ending, self.machine.seconds_until_stop(now)) {
            (false, Some(seconds)) => {
                log!("end: {app} released the mic; stopping in {seconds:.0} s if it does not return");
            }
            (true, None) => log!("end: {app} has the mic again; still recording"),
            _ => {}
        }
    }

    fn ask(&mut self, app: &str) {
        let events = self.candidates(Some(app), None);
        let chosen = events.first().cloned();
        self.question = Question { app: app.to_owned(), events, chosen, asked: true, picked: false };
        let facts = self.desktop.facts();
        let (panel, notification) = self.panel_and_notification();
        log!("question: {app} (panel={panel} notification={notification})");
        if panel {
            self.show(PROMPT, json!({"kind": "question"}));
        }
        if notification {
            let action = |id: &str, label: String| (id.to_owned(), label);
            let mut actions = vec![action("record", text!("Record just audio"))];
            if checks::screen_works(&facts) {
                actions.push(action("record_screen", text!("Record with screen")));
            }
            actions.push(action("ignore", text!("Ignore")));
            self.desktop.notify(&Notification {
                id: NOTIFICATION.into(),
                title: text!("Record this meeting?"),
                body: format!("{}\n{}", self.question.line(), self.question.detail()),
                actions,
                urgent: true,
            });
        }
    }

    pub fn panel_and_notification(&self) -> (bool, bool) {
        let notifications = checks::notifications_work(&self.desktop.facts());
        match self.config.prompt {
            PromptMode::Panel => (true, false),
            PromptMode::Notification => (!notifications, notifications),
            PromptMode::Auto | PromptMode::Both => (true, notifications),
        }
    }

    pub fn withdraw_question(&mut self) {
        self.desktop.hide_window(PROMPT);
        self.desktop.withdraw(NOTIFICATION);
    }

    pub fn question_notification(&mut self, action: &str) {
        match action {
            "record" => self.record_now(Some(false), "notification"),
            "record_screen" => self.record_now(Some(true), "notification"),
            "ignore" => self.ignore(),
            _ if self.question.asked => self.show(PROMPT, json!({"kind": "question"})),
            _ => {}
        }
    }

    pub fn ignore(&mut self) {
        self.withdraw_question();
        self.machine.ignore();
        self.question = Question::default();
        log!("ignored: {}", self.machine.app.as_deref().unwrap_or("?"));
    }

    pub fn choose_event(&mut self, index: usize) {
        if !self.question.asked {
            return;
        }
        self.question.chosen = self.question.events.get(index).cloned();
        self.question.picked = true;
        log!("question: {} chosen", if self.question.chosen.is_some() { "an event" } else { "no event" });
    }

    pub fn take_question_event(&mut self, app: Option<&str>) -> (Option<Event>, BTreeSet<String>) {
        let question = std::mem::take(&mut self.question);
        if question.picked {
            let dismissed = question.dismissed();
            return (question.chosen, dismissed);
        }
        let current = || self.candidates(app, None).into_iter().next();
        (question.chosen.or_else(current), BTreeSet::new())
    }
}
