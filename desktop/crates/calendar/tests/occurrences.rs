use chrono::{DateTime, Local, TimeDelta, TimeZone, Utc};
use tacito_calendar::{Window, events};
use tacito_core::events::Event;

fn utc(text: &str) -> DateTime<Local> {
    let moment = chrono::NaiveDateTime::parse_from_str(text, "%Y-%m-%d %H:%M").unwrap();
    Utc.from_utc_datetime(&moment).with_timezone(&Local)
}

fn day(date: &str) -> Window {
    let since = utc(&format!("{date} 00:00"));
    Window { since, until: since + TimeDelta::days(1) }
}

fn calendar(body: &str) -> String {
    format!("BEGIN:VCALENDAR\nX-WR-CALNAME:bob@example.com\n{body}\nEND:VCALENDAR\n")
}

fn starts(found: &[Event]) -> Vec<DateTime<Local>> {
    found.iter().map(|event| event.start).collect()
}

const WEEKLY: &str = "BEGIN:VEVENT
UID:weekly@example.com
SUMMARY:Weekly sync
DTSTART;TZID=Romance Standard Time:20261001T100000
DTEND;TZID=Romance Standard Time:20261001T103000
RRULE:FREQ=WEEKLY;BYDAY=TH;UNTIL=20261231
EXDATE;TZID=Romance Standard Time:20261210T100000
ORGANIZER;CN=Alice Martin:mailto:alice@example.com
ATTENDEE;CN=Alice Martin;PARTSTAT=ACCEPTED:mailto:alice@example.com
ATTENDEE;PARTSTAT=DECLINED:MAILTO:Bob@example.com
ATTENDEE;CN=Room 3;CUTYPE=ROOM:mailto:room3@example.com
LOCATION:https://meet.google.com/abc-defg-hij
END:VEVENT
BEGIN:VEVENT
UID:weekly@example.com
SUMMARY:Weekly sync (moved)
RECURRENCE-ID;TZID=Romance Standard Time:20261203T100000
DTSTART;TZID=Romance Standard Time:20261203T160000
DTEND;TZID=Romance Standard Time:20261203T163000
END:VEVENT";

#[test]
fn a_weekly_meeting_follows_daylight_saving() {
    let text = calendar(WEEKLY);
    let summer = events(&text, "Work", "", &day("2026-10-08"));
    assert_eq!(starts(&summer), [utc("2026-10-08 08:00")]);
    let winter = events(&text, "Work", "", &day("2026-11-05"));
    assert_eq!(starts(&winter), [utc("2026-11-05 09:00")]);
    let event = &winter[0];
    assert_eq!(event.end - event.start, TimeDelta::minutes(30));
    assert_eq!(event.organizer.as_deref(), Some("Alice Martin"));
    assert_eq!(event.participants(), ["Alice Martin", "bob@example.com"]);
    assert_eq!(event.video_link.as_deref(), Some("https://meet.google.com/abc-defg-hij"));
    assert_eq!(event.calendar, "Work");
    assert!(event.declined);
}

#[test]
fn moved_and_removed_occurrences_do_not_appear_at_their_old_time() {
    let text = calendar(WEEKLY);
    let moved = events(&text, "Work", "", &day("2026-12-03"));
    assert_eq!(starts(&moved), [utc("2026-12-03 15:00")]);
    assert_eq!(moved[0].title, "Weekly sync (moved)");
    assert!(events(&text, "Work", "", &day("2026-12-10")).is_empty());
    assert_eq!(events(&text, "Work", "", &day("2026-12-31")).len(), 1);
    assert!(events(&text, "Work", "", &day("2027-01-07")).is_empty());
}

#[test]
fn single_events_are_read_in_every_usual_shape() {
    let text = calendar(
        "BEGIN:VEVENT\nUID:1\nSUMMARY:By duration\nDTSTART:20261202T090000Z\nDURATION:PT1H30M\nEND:VEVENT
BEGIN:VEVENT\nUID:2\nSUMMARY:All day\nDTSTART;VALUE=DATE:20261202\nEND:VEVENT
BEGIN:VEVENT\nUID:3\nSUMMARY:Cancelled\nSTATUS:CANCELLED\nDTSTART:20261202T100000Z\nEND:VEVENT
BEGIN:VEVENT\nDTSTART:20261202T110000\nDTEND:20261202T113000\nEND:VEVENT
BEGIN:VEVENT\nUID:5\nSUMMARY:Crosses midnight\nDTSTART:20261201T233000Z\nDTEND:20261202T003000Z\nEND:VEVENT",
    );
    let found =
        events(&text, "Work", "", &Window { since: utc("2026-12-02 00:00"), until: utc("2026-12-03 00:00") });
    let titles: Vec<&str> = found.iter().map(|event| event.title.as_str()).collect();
    assert_eq!(titles, ["By duration", "Meeting", "Crosses midnight"]);
    assert_eq!(found[0].end - found[0].start, TimeDelta::minutes(90));
    assert!(!found[0].declined);
}

#[test]
fn extra_dates_and_daily_rules_are_expanded() {
    let text = calendar(
        "BEGIN:VEVENT\nUID:d\nSUMMARY:Daily\nDTSTART:20261130T090000Z\nDTEND:20261130T091500Z\nRRULE:FREQ=DAILY;COUNT=2\nRDATE:20261210T120000Z,20261211T120000Z\nEND:VEVENT",
    );
    let week = Window { since: utc("2026-11-29 00:00"), until: utc("2026-12-31 00:00") };
    let expected = ["2026-11-30 09:00", "2026-12-01 09:00", "2026-12-10 12:00", "2026-12-11 12:00"].map(utc);
    assert_eq!(starts(&events(&text, "Work", "", &week)), expected);
}
