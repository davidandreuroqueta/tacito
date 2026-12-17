use crate::events::{self, Event};
use crate::l10n::Phrase;
use crate::phrase;
use chrono::{DateTime, Local};
use std::collections::BTreeSet;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Phase {
    Free,
    Candidate,
    Asking,
    Ignored,
    Recording,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum StopReason {
    MeetingEnded,
    MaxDuration,
    MeetingChanged,
    ByHand,
    Discarded,
}

impl StopReason {
    pub fn phrase(self) -> Phrase {
        match self {
            StopReason::MeetingEnded => phrase!("the meeting has ended"),
            StopReason::MaxDuration => phrase!("the maximum duration was reached"),
            StopReason::MeetingChanged => phrase!("another meeting has started"),
            StopReason::ByHand => phrase!("stopped by hand"),
            StopReason::Discarded => phrase!("discarded"),
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Action {
    Ask(String),
    WithdrawQuestion,
    Stop(StopReason),
}

#[derive(Clone, Debug, Default)]
pub struct Observation {
    pub with_microphone: BTreeSet<String>,
    pub running: BTreeSet<String>,
    pub browsers: BTreeSet<String>,
    pub browser_meeting: bool,
    pub event: Option<Event>,
}

impl Observation {
    pub fn app_in_meeting(&self) -> Option<&String> {
        let native = self.with_microphone.difference(&self.browsers).next();
        let browser = || self.with_microphone.intersection(&self.browsers).next();
        native.or_else(|| self.browser_meeting.then(browser).flatten())
    }
}

#[derive(Clone, Copy, Debug)]
pub struct Limits {
    pub detect_after_s: f64,
    pub end_after_s: f64,
    pub max_hours: f64,
}

const CLOSED_APP_WAIT_S: f64 = 5.0;

#[derive(Debug)]
pub struct DetectionMachine {
    pub limits: Limits,
    pub phase: Phase,
    pub app: Option<String>,
    pub recording_start: Option<DateTime<Local>>,
    pub recording_event: Option<Event>,
    pub last_change: Option<String>,
    dismissed: BTreeSet<String>,
    microphone_since: Option<DateTime<Local>>,
    released_at: Option<DateTime<Local>>,
    end_wait_s: f64,
}

fn elapsed(since: DateTime<Local>, now: DateTime<Local>) -> f64 {
    (now - since).as_seconds_f64()
}

impl DetectionMachine {
    pub fn new(limits: Limits) -> DetectionMachine {
        DetectionMachine {
            limits,
            phase: Phase::Free,
            app: None,
            recording_start: None,
            recording_event: None,
            last_change: None,
            dismissed: BTreeSet::new(),
            microphone_since: None,
            released_at: None,
            end_wait_s: 0.0,
        }
    }

    pub fn seconds_until_stop(&self, now: DateTime<Local>) -> Option<f64> {
        let waiting = self.phase == Phase::Recording && self.app.is_some();
        let released = self.released_at.filter(|_| waiting)?;
        Some((self.end_wait_s - elapsed(released, now)).max(0.0))
    }

    pub fn tick(&mut self, observation: &Observation, now: DateTime<Local>) -> Vec<Action> {
        match self.phase {
            Phase::Free => {
                if let Some(app) = observation.app_in_meeting() {
                    self.phase = Phase::Candidate;
                    self.app = Some(app.clone());
                    self.microphone_since = Some(now);
                }
                Vec::new()
            }
            Phase::Candidate => self.tick_candidate(observation, now),
            Phase::Asking => {
                if self.continues(observation, now) {
                    return Vec::new();
                }
                self.reset();
                vec![Action::WithdrawQuestion]
            }
            Phase::Ignored => {
                if !self.continues(observation, now) {
                    self.reset();
                }
                Vec::new()
            }
            Phase::Recording => self.tick_recording(observation, now),
        }
    }

    fn tick_candidate(&mut self, observation: &Observation, now: DateTime<Local>) -> Vec<Action> {
        let Some(app) = observation.app_in_meeting().cloned() else {
            self.reset();
            return Vec::new();
        };
        self.app = Some(app.clone());
        if elapsed(self.microphone_since.unwrap_or(now), now) < self.limits.detect_after_s {
            return Vec::new();
        }
        self.phase = Phase::Asking;
        self.released_at = None;
        vec![Action::Ask(app)]
    }

    fn tick_recording(&mut self, observation: &Observation, now: DateTime<Local>) -> Vec<Action> {
        if self.recording_start.is_some_and(|start| elapsed(start, now) >= self.limits.max_hours * 3600.0) {
            self.reset();
            return vec![Action::Stop(StopReason::MaxDuration)];
        }
        let Some(app) = self.app.clone() else { return Vec::new() };
        let released = self.released_at;
        if !self.continues(observation, now) {
            self.reset();
            return vec![Action::Stop(StopReason::MeetingEnded)];
        }
        let came_back = released.filter(|_| self.released_at.is_none());
        let (Some(released), Some(start)) = (came_back, self.recording_start) else { return Vec::new() };
        let new_event = observation.event.as_ref().filter(|event| !self.dismissed.contains(&event.id));
        let Some(change) = events::change(self.recording_event.as_ref(), new_event, start) else {
            return Vec::new();
        };
        self.reset();
        self.last_change =
            Some(format!("{app} released the mic {:.0} s and {change}", elapsed(released, now)));
        self.phase = Phase::Asking;
        self.app = Some(app.clone());
        vec![Action::Stop(StopReason::MeetingChanged), Action::Ask(app)]
    }

    fn continues(&mut self, observation: &Observation, now: DateTime<Local>) -> bool {
        let Some(app) = &self.app else { return true };
        if observation.with_microphone.contains(app) {
            self.released_at = None;
            return true;
        }
        let released = *self.released_at.get_or_insert(now);
        self.end_wait_s = if observation.running.contains(app) {
            self.limits.end_after_s
        } else {
            self.limits.end_after_s.min(CLOSED_APP_WAIT_S)
        };
        elapsed(released, now) < self.end_wait_s
    }

    fn reset(&mut self) {
        self.phase = Phase::Free;
        self.app = None;
        self.microphone_since = None;
        self.released_at = None;
        self.recording_start = None;
        self.recording_event = None;
        self.dismissed.clear();
    }

    pub fn events_to_skip(&self) -> BTreeSet<String> {
        let recorded = self.recording_event.iter().map(|event| event.id.clone());
        self.dismissed.iter().cloned().chain(recorded).collect()
    }

    pub fn start_recording(
        &mut self,
        now: DateTime<Local>,
        app: Option<&str>,
        event: Option<Event>,
        mut dismissed: BTreeSet<String>,
    ) {
        if let Some(app) = app {
            self.app = Some(app.to_owned());
        }
        if let Some(event) = &event {
            dismissed.remove(&event.id);
        }
        self.phase = Phase::Recording;
        self.recording_start = Some(now);
        self.released_at = None;
        self.microphone_since = None;
        self.recording_event = event;
        self.dismissed = dismissed;
    }

    pub fn change_recording_event(&mut self, event: Option<Event>) {
        if self.phase != Phase::Recording {
            return;
        }
        if let Some(previous) = self.recording_event.take() {
            self.dismissed.insert(previous.id);
        }
        if let Some(event) = &event {
            self.dismissed.remove(&event.id);
        }
        self.recording_event = event;
    }

    pub fn ignore(&mut self) {
        if matches!(self.phase, Phase::Asking | Phase::Candidate) {
            self.phase = Phase::Ignored;
            self.released_at = None;
        }
    }

    pub fn stop_by_hand(&mut self, meeting_continues: bool) {
        let app = self.app.take();
        self.reset();
        if meeting_continues && app.is_some() {
            self.phase = Phase::Ignored;
            self.app = app;
        }
    }
}
