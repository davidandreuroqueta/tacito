use chrono::{DateTime, TimeZone};
use std::fmt::Display;

const LONGEST: usize = 60;
const REPLY_MARKS: [&str; 5] = ["re:", "fw:", "rv:", "fwd:", "aw:"];

pub fn clean(title: &str) -> String {
    let mut rest = title.trim();
    while let Some(after) = without_reply_mark(rest) {
        rest = after;
    }
    let spaced: String = rest.chars().map(|letter| if is_forbidden(letter) { ' ' } else { letter }).collect();
    let mut slug = spaced.split_whitespace().collect::<Vec<_>>().join("-");
    while slug.contains("--") {
        slug = slug.replace("--", "-");
    }
    let slug = slug.trim_matches(['-', '.', '·']);
    let short: String = slug.chars().take(LONGEST).collect();
    let short = if slug.chars().count() > LONGEST { short.trim_matches('-') } else { &short };
    if short.is_empty() { "Meeting".to_owned() } else { short.to_owned() }
}

fn without_reply_mark(text: &str) -> Option<&str> {
    let mark = REPLY_MARKS
        .iter()
        .find(|mark| text.get(..mark.len()).is_some_and(|start| start.eq_ignore_ascii_case(mark)))?;
    Some(text[mark.len()..].trim_start())
}

fn is_forbidden(letter: char) -> bool {
    "/:\\?%*|\"<>\n\r\t".contains(letter) || letter.is_control()
}

pub fn folder<Zone: TimeZone>(date: &DateTime<Zone>, title: &str) -> String
where
    Zone::Offset: Display,
{
    format!("{}_{}", date.format("%Y-%m-%d_%H%M"), clean(title))
}

pub fn iso<Zone: TimeZone>(date: &DateTime<Zone>) -> String
where
    Zone::Offset: Display,
{
    date.format("%Y-%m-%dT%H:%M:%S%:z").to_string()
}

#[cfg(test)]
mod tests {
    use super::{clean, folder, iso};
    use chrono::{FixedOffset, TimeZone};

    #[test]
    fn a_title_becomes_a_safe_folder_name() {
        assert_eq!(clean("Re: FW:  Acme / Globex: plan?"), "Acme-Globex-plan");
        assert_eq!(clean("  ...  "), "Meeting");
        assert_eq!(clean("a -- b"), "a-b");
        assert_eq!(clean(&"word ".repeat(30)).chars().count(), 59);
        assert_eq!(clean("Reunión de José"), "Reunión-de-José");
    }

    #[test]
    fn the_folder_starts_with_the_local_date() {
        let date = FixedOffset::east_opt(3600).unwrap().with_ymd_and_hms(2026, 12, 2, 10, 5, 0).unwrap();
        assert_eq!(folder(&date, "Acme review"), "2026-12-02_1005_Acme-review");
        assert_eq!(iso(&date), "2026-12-02T10:05:00+01:00");
    }
}
