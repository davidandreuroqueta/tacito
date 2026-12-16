use chrono::{DateTime, Local, TimeZone};
use std::collections::BTreeSet;
use tacito_core::detection::{Action, DetectionMachine, Limits, Observation, Phase, StopReason};
use tacito_core::events::Event;

const LIMITS: Limits = Limits { detect_after_s: 5.0, end_after_s: 20.0, max_hours: 1.0 };

fn at(second: i64) -> DateTime<Local> {
    Local.timestamp_opt(1_000_000 + second, 0).unwrap()
}

fn set(names: &[&str]) -> BTreeSet<String> {
    names.iter().map(|name| (*name).to_owned()).collect()
}

fn observing(microphone: &[&str], event: Option<&Event>) -> Observation {
    Observation {
        with_microphone: set(microphone),
        running: set(&["Teams"]),
        browsers: set(&["Browser"]),
        browser_meeting: false,
        event: event.cloned(),
    }
}

fn event(id: &str, start: i64, end: i64) -> Event {
    Event {
        id: id.into(),
        title: id.into(),
        start: at(start),
        end: at(end),
        calendar: "Work".into(),
        organizer: None,
        attendees: Vec::new(),
        declined: false,
        video_link: None,
    }
}

fn asking() -> DetectionMachine {
    let mut machine = DetectionMachine::new(LIMITS);
    assert_eq!(machine.tick(&observing(&["Teams"], None), at(0)), []);
    assert_eq!(machine.tick(&observing(&["Teams"], None), at(6)), [Action::Ask("Teams".into())]);
    machine
}

fn recording(event: Option<Event>) -> DetectionMachine {
    let mut machine = DetectionMachine::new(LIMITS);
    machine.start_recording(at(0), Some("Teams"), event, BTreeSet::new());
    machine
}

fn comes_back(machine: &mut DetectionMachine, released: i64, next: Option<&Event>) -> Vec<Action> {
    assert_eq!(machine.tick(&observing(&[], next), at(released)), []);
    machine.tick(&observing(&["Teams"], next), at(released + 2))
}

fn cut() -> Vec<Action> {
    vec![Action::Stop(StopReason::MeetingChanged), Action::Ask("Teams".into())]
}

#[test]
fn it_asks_after_a_while_and_never_records_by_itself() {
    let mut machine = asking();
    for second in (8..600).step_by(2) {
        assert_eq!(machine.tick(&observing(&["Teams"], None), at(second)), []);
    }
    assert_eq!(machine.phase, Phase::Asking);
}

#[test]
fn the_end_of_the_meeting_stops_the_recording() {
    let mut machine = recording(None);
    assert_eq!(machine.tick(&observing(&[], None), at(100)), []);
    assert_eq!(machine.tick(&observing(&["Teams"], None), at(110)), []);
    assert_eq!(machine.tick(&observing(&[], None), at(200)), []);
    assert_eq!(machine.seconds_until_stop(at(205)), Some(15.0));
    assert_eq!(machine.tick(&observing(&[], None), at(221)), [Action::Stop(StopReason::MeetingEnded)]);
    assert_eq!(machine.phase, Phase::Free);
}

#[test]
fn a_closed_app_ends_sooner() {
    let mut machine = recording(None);
    let closed = Observation::default();
    assert_eq!(machine.tick(&closed, at(10)), []);
    assert_eq!(machine.seconds_until_stop(at(12)), Some(3.0));
    assert_eq!(machine.tick(&closed, at(16)), [Action::Stop(StopReason::MeetingEnded)]);
}

#[test]
fn an_ignored_meeting_is_not_asked_about_again_until_the_next_one() {
    let mut machine = asking();
    machine.ignore();
    assert_eq!(machine.tick(&observing(&["Teams"], None), at(60)), []);
    assert_eq!(machine.tick(&observing(&[], None), at(70)), []);
    assert_eq!(machine.tick(&observing(&[], None), at(95)), []);
    assert_eq!(machine.phase, Phase::Free);
    machine.tick(&observing(&["Teams"], None), at(100));
    assert_eq!(machine.tick(&observing(&["Teams"], None), at(106)), [Action::Ask("Teams".into())]);
}

#[test]
fn hanging_up_first_withdraws_the_question() {
    let mut machine = asking();
    assert_eq!(machine.tick(&observing(&[], None), at(10)), []);
    assert_eq!(machine.tick(&observing(&[], None), at(31)), [Action::WithdrawQuestion]);
}

#[test]
fn a_browser_needs_a_hint_of_a_meeting() {
    let mut machine = DetectionMachine::new(LIMITS);
    machine.tick(&observing(&["Browser"], None), at(0));
    assert_eq!(machine.phase, Phase::Free);
    let hinted = Observation { browser_meeting: true, ..observing(&["Browser"], None) };
    machine.tick(&hinted, at(12));
    assert_eq!(machine.tick(&hinted, at(18)), [Action::Ask("Browser".into())]);
}

#[test]
fn a_candidate_that_releases_the_microphone_is_forgotten() {
    let mut machine = DetectionMachine::new(LIMITS);
    machine.tick(&observing(&["Teams"], None), at(0));
    assert_eq!(machine.tick(&observing(&[], None), at(6)), []);
    assert_eq!(machine.phase, Phase::Free);
}

#[test]
fn a_recording_has_a_maximum_duration() {
    let mut machine = DetectionMachine::new(LIMITS);
    machine.start_recording(at(0), None, None, BTreeSet::new());
    assert_eq!(machine.tick(&observing(&[], None), at(3599)), []);
    assert_eq!(machine.tick(&observing(&[], None), at(3601)), [Action::Stop(StopReason::MaxDuration)]);
}

#[test]
fn the_next_meeting_of_the_calendar_cuts_the_recording() {
    let next = event("next", 1740, 3540);
    let mut machine = recording(Some(event("recorded", -60, 1740)));
    assert_eq!(comes_back(&mut machine, 1793, Some(&next)), cut());
    assert_eq!(machine.phase, Phase::Asking);
    assert!(machine.last_change.as_ref().unwrap().contains("next"));
    assert_eq!(machine.tick(&observing(&["Teams"], Some(&next)), at(1800)), []);
    assert_eq!(comes_back(&mut recording(Some(event("a", -60, 1740))), 1680, Some(&next)), cut());
    assert_eq!(comes_back(&mut recording(None), 1810, Some(&next)), cut());
}

#[test]
fn the_same_meeting_is_never_cut() {
    let recorded = event("a", 0, 3400);
    assert_eq!(comes_back(&mut recording(Some(recorded.clone())), 600, Some(&recorded)), []);
    assert_eq!(comes_back(&mut recording(Some(recorded.clone())), 2700, Some(&event("b", 1800, 3600))), []);
    assert_eq!(comes_back(&mut recording(Some(recorded)), 1900, None), []);
    assert_eq!(comes_back(&mut recording(None), 600, Some(&event("b", -300, 3600))), []);
    let mut talking = recording(Some(event("a", 0, 1800)));
    assert_eq!(talking.tick(&observing(&["Teams"], Some(&event("b", 1800, 3600))), at(1900)), []);
}

#[test]
fn an_event_the_user_took_away_does_not_cut() {
    let mut machine = recording(None);
    machine.change_recording_event(Some(event("wrong", 1700, 3600)));
    machine.change_recording_event(None);
    assert_eq!(machine.events_to_skip(), set(&["wrong"]));
    assert_eq!(comes_back(&mut machine, 1800, Some(&event("wrong", 1700, 3600))), []);
    machine.change_recording_event(Some(event("wrong", 1700, 3600)));
    assert_eq!(machine.recording_event.as_ref().unwrap().id, "wrong");
    let mut idle = DetectionMachine::new(LIMITS);
    idle.change_recording_event(Some(event("x", 0, 1)));
    assert!(idle.recording_event.is_none());
}

#[test]
fn stopping_by_hand_does_not_ask_about_the_same_call_again() {
    let mut machine = recording(None);
    machine.stop_by_hand(true);
    assert_eq!((machine.phase, machine.app.as_deref()), (Phase::Ignored, Some("Teams")));
    let mut ended = recording(None);
    ended.stop_by_hand(false);
    assert_eq!(ended.phase, Phase::Free);
}

#[test]
fn every_reason_has_a_phrase() {
    for reason in [
        StopReason::MeetingEnded,
        StopReason::MaxDuration,
        StopReason::MeetingChanged,
        StopReason::ByHand,
        StopReason::Discarded,
    ] {
        assert!(!reason.phrase().english.is_empty());
    }
}
