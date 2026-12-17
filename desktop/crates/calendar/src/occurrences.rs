use crate::ics::{self, Component, Property};
use crate::source::Window;
use crate::zones;
use chrono::{DateTime, Local, NaiveDateTime, TimeDelta, TimeZone, Utc};
use rrule::{RRuleSet, Tz};
use std::collections::{BTreeMap, BTreeSet};
use tacito_core::events::{Attendee, Event, video_link};
use tacito_core::text;

const LONGEST_EVENT: TimeDelta = TimeDelta::days(1);
const MOST_OCCURRENCES: u16 = 200;
const LINK_SOURCES: [&str; 5] =
    ["X-GOOGLE-CONFERENCE", "X-MICROSOFT-SKYPETEAMSMEETINGURL", "URL", "LOCATION", "DESCRIPTION"];

pub fn events(text: &str, calendar: &str, account: &str, window: &Window) -> Vec<Event> {
    let document = ics::read(text);
    let me = [Some(account), document.name.as_deref()];
    let me: Vec<String> = me.into_iter().flatten().filter(|name| name.contains('@')).map(lowered).collect();
    let mut moved: BTreeMap<String, BTreeSet<DateTime<Utc>>> = BTreeMap::new();
    for event in &document.events {
        if let (Some(id), Some(original)) = (event.text("UID"), event.get("RECURRENCE-ID").and_then(moment)) {
            moved.entry(id).or_default().insert(original.to_utc());
        }
    }
    let mut found = Vec::new();
    for component in document.events.iter().filter(|event| is_current(event)) {
        let Some(start) = component.get("DTSTART").and_then(moment) else { continue };
        let length = length(component, start);
        let exceptions = match component.get("RECURRENCE-ID") {
            Some(_) => None,
            None => component.text("UID").and_then(|id| moved.get(&id)),
        };
        for start in starts(component, start, window) {
            if start < window.until
                && start + length > window.since
                && exceptions.is_none_or(|exceptions| !exceptions.contains(&start.to_utc()))
            {
                found.push(event(component, calendar, &me, start, start + length));
            }
        }
    }
    found
}

fn lowered(text: &str) -> String {
    text.trim().to_lowercase()
}

fn is_current(component: &Component) -> bool {
    component.text("STATUS").is_none_or(|status| !status.eq_ignore_ascii_case("CANCELLED"))
}

fn moment(property: &Property) -> Option<DateTime<Tz>> {
    read_moment(&property.value, property.parameter("TZID"))
}

fn read_moment(value: &str, zone: Option<&str>) -> Option<DateTime<Tz>> {
    let value = value.trim();
    let (digits, zone) = match value.strip_suffix('Z') {
        Some(digits) => (digits, Tz::UTC),
        None => (value, zone.map_or(Tz::LOCAL, zones::named)),
    };
    let naive = NaiveDateTime::parse_from_str(digits, "%Y%m%dT%H%M%S").ok()?;
    zone.from_local_datetime(&naive).earliest()
}

fn length(component: &Component, start: DateTime<Tz>) -> TimeDelta {
    let end = component.get("DTEND").and_then(moment).map(|end| end - start);
    let stated = || component.text("DURATION").and_then(|duration| read_duration(&duration));
    end.or_else(stated).unwrap_or_default().max(TimeDelta::zero())
}

fn read_duration(text: &str) -> Option<TimeDelta> {
    let mut total = 0;
    let mut number = String::new();
    for letter in text.strip_prefix('P')?.chars() {
        let unit = match letter {
            'W' => 604_800,
            'D' => 86_400,
            'H' => 3600,
            'M' => 60,
            'S' => 1,
            'T' => continue,
            digit => {
                number.push(digit);
                continue;
            }
        };
        total += std::mem::take(&mut number).parse::<i64>().ok()? * unit;
    }
    Some(TimeDelta::seconds(total))
}

fn starts(component: &Component, start: DateTime<Tz>, window: &Window) -> Vec<DateTime<Local>> {
    let Some(rules) = recurrence(component, start) else { return vec![start.with_timezone(&Local)] };
    let since = (window.since - LONGEST_EVENT).with_timezone(&Tz::UTC);
    let until = window.until.with_timezone(&Tz::UTC);
    let found = rules.after(since).before(until).all(MOST_OCCURRENCES).dates;
    found.into_iter().map(|start| start.with_timezone(&Local)).collect()
}

fn recurrence(component: &Component, start: DateTime<Tz>) -> Option<RRuleSet> {
    let rule = component.get("RRULE")?;
    let mut rules = format!("DTSTART:{}", start.naive_local().format("%Y%m%dT%H%M%S"));
    if !start.timezone().is_local() {
        rules.insert_str("DTSTART".len(), &format!(";TZID={}", start.timezone().name()));
    }
    rules.push_str(&format!("\nRRULE:{}", with_utc_limit(&rule.value, start.timezone())));
    let mut rules: RRuleSet = rules.parse().ok()?;
    for (name, included) in [("EXDATE", false), ("RDATE", true)] {
        for property in component.all(name) {
            let moments = property.value.split(',');
            for moment in moments.filter_map(|value| read_moment(value, property.parameter("TZID"))) {
                rules = if included { rules.rdate(moment) } else { rules.exdate(moment) };
            }
        }
    }
    Some(rules)
}

fn with_utc_limit(rule: &str, zone: Tz) -> String {
    let parts = rule.trim().split(';').map(|part| {
        let Some(limit) = part.strip_prefix("UNTIL=") else { return part.to_owned() };
        let full = if limit.contains('T') { limit.to_owned() } else { format!("{limit}T235959") };
        let moment = read_moment(&full, None).filter(|_| full.ends_with('Z')).or_else(|| {
            let naive = NaiveDateTime::parse_from_str(&full, "%Y%m%dT%H%M%S").ok()?;
            zone.from_local_datetime(&naive).earliest()
        });
        let Some(moment) = moment else { return part.to_owned() };
        if zone.is_local() {
            format!("UNTIL={}", moment.with_timezone(&Local).format("%Y%m%dT%H%M%S"))
        } else {
            format!("UNTIL={}Z", moment.to_utc().format("%Y%m%dT%H%M%S"))
        }
    });
    parts.collect::<Vec<_>>().join(";")
}

fn event(
    component: &Component,
    calendar: &str,
    me: &[String],
    start: DateTime<Local>,
    end: DateTime<Local>,
) -> Event {
    let attendees: Vec<(Attendee, &Property)> = component
        .all("ATTENDEE")
        .filter(|property| !matches!(property.parameter("CUTYPE"), Some("RESOURCE" | "ROOM")))
        .filter_map(|property| person(property).map(|attendee| (attendee, property)))
        .collect();
    let declined = attendees.iter().any(|(attendee, property)| {
        attendee.email.as_ref().is_some_and(|email| me.contains(email))
            && property.parameter("PARTSTAT") == Some("DECLINED")
    });
    let places: Vec<String> = LINK_SOURCES.iter().filter_map(|name| component.text(name)).collect();
    let title = component.text("SUMMARY").unwrap_or_else(|| text!("Meeting"));
    Event {
        id: component.text("UID").unwrap_or_else(|| format!("{title}-{}", start.timestamp())),
        title,
        start,
        end,
        calendar: calendar.to_owned(),
        organizer: component.get("ORGANIZER").and_then(person).map(|organizer| organizer.name),
        attendees: attendees.into_iter().map(|(attendee, _)| attendee).collect(),
        declined,
        video_link: video_link(&places.join(" ")),
    }
}

fn person(property: &Property) -> Option<Attendee> {
    let address = property.value.trim();
    let email = address
        .get(..7)
        .filter(|scheme| scheme.eq_ignore_ascii_case("mailto:"))
        .map(|_| lowered(&address[7..]))
        .filter(|email| email.contains('@'));
    let name = property.parameter("CN").map(str::trim).filter(|name| !name.is_empty());
    let name = name.map(str::to_owned).or_else(|| email.clone())?;
    Some(Attendee { name, email })
}
