use crate::legacy::{self, Kind};
use crate::names;
use chrono::{DateTime, Local};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use std::collections::{BTreeMap, BTreeSet};
use std::path::{Path, PathBuf};

const LONGEST_TITLE: usize = 300;
const MOST_PARTICIPANTS: usize = 100;

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct Goal {
    pub text: String,
    #[serde(default)]
    pub covered: bool,
}

#[derive(Clone, Debug, PartialEq)]
pub struct BriefEvent {
    pub title: String,
    pub start: DateTime<Local>,
    pub end: DateTime<Local>,
    pub participants: Vec<String>,
}

pub fn arguments(event: &BriefEvent, folder: &Path) -> Vec<String> {
    let participants: Vec<String> = event
        .participants
        .iter()
        .map(|name| name.replace(',', " ").trim().to_owned())
        .filter(|name| !name.is_empty())
        .take(MOST_PARTICIPANTS)
        .collect();
    let title: String = event.title.chars().take(LONGEST_TITLE).collect();
    let mut arguments: Vec<String> = ["brief", "event", "--title"].map(str::to_owned).to_vec();
    arguments.extend([
        title,
        "--start".into(),
        names::iso(&event.start),
        "--end".into(),
        names::iso(&event.end),
    ]);
    if !participants.is_empty() {
        arguments.extend(["--participants".into(), participants.join(",")]);
    }
    arguments.extend(["--folder".into(), folder.display().to_string()]);
    arguments
}

pub fn with_goals(data: Option<&[u8]>, goals: &[Goal]) -> Vec<u8> {
    let mut brief = data
        .and_then(|data| legacy::read(Kind::Brief, data))
        .filter(Value::is_object)
        .unwrap_or_else(|| json!({"ok": true}));
    let kept: Vec<Goal> = goals
        .iter()
        .map(|goal| Goal { text: goal.text.trim().to_owned(), covered: goal.covered })
        .filter(|goal| !goal.text.is_empty())
        .collect();
    brief["goals"] = json!(kept);
    serde_json::to_vec(&brief).unwrap_or_default()
}

pub fn goals_in(brief: &Value) -> Vec<Goal> {
    let goals = brief.get("goals").and_then(Value::as_array).cloned().unwrap_or_default();
    goals
        .into_iter()
        .filter_map(|goal| match goal {
            Value::String(text) => Some(Goal { text, covered: false }),
            goal => serde_json::from_value(goal).ok(),
        })
        .collect()
}

pub fn cleared() -> Vec<u8> {
    let empty =
        json!({"ok": true, "brief_md": "", "goals": [], "ai": false, "previous": [], "open_tasks": []});
    serde_json::to_vec(&empty).unwrap_or_default()
}

#[derive(Debug, Default)]
pub struct BriefRuns {
    latest: BTreeMap<PathBuf, u64>,
    running: BTreeMap<PathBuf, u64>,
    stale_on_disk: BTreeSet<PathBuf>,
}

#[derive(Debug, PartialEq, Eq)]
pub struct Finish {
    pub current: bool,
    pub clear_file: bool,
}

impl BriefRuns {
    pub fn is_running(&self, folder: &Path) -> bool {
        self.running.get(folder).is_some_and(|count| *count > 0)
    }

    pub fn launch(&mut self, folder: &Path) -> u64 {
        *self.running.entry(folder.to_path_buf()).or_default() += 1;
        self.supersede(folder)
    }

    pub fn supersede(&mut self, folder: &Path) -> u64 {
        let latest = self.latest.entry(folder.to_path_buf()).or_default();
        *latest += 1;
        *latest
    }

    pub fn finish(&mut self, folder: &Path, run: u64, succeeded: bool) -> Finish {
        if let Some(count) = self.running.get_mut(folder) {
            *count = count.saturating_sub(1);
        }
        let current = self.latest.get(folder) == Some(&run);
        if succeeded && current {
            self.stale_on_disk.remove(folder);
        } else if succeeded {
            self.stale_on_disk.insert(folder.to_path_buf());
        }
        let idle = !self.is_running(folder);
        if idle {
            self.running.remove(folder);
        }
        Finish { current, clear_file: idle && self.stale_on_disk.remove(folder) }
    }
}

#[cfg(test)]
mod tests {
    use super::{BriefEvent, BriefRuns, Finish, Goal, arguments, cleared, goals_in, with_goals};
    use chrono::{Local, TimeZone};
    use serde_json::{Value, json};
    use std::path::Path;

    #[test]
    fn the_event_becomes_the_arguments_of_the_brief() {
        let start = Local.with_ymd_and_hms(2026, 12, 2, 10, 0, 0).unwrap();
        let end = Local.with_ymd_and_hms(2026, 12, 2, 10, 30, 0).unwrap();
        let participants = vec!["Alice, Martin".into(), " ".into(), "Bob".into()];
        let event = BriefEvent { title: "Acme".into(), start, end, participants };
        let found = arguments(&event, Path::new("/m"));
        assert_eq!(found[..4], ["brief", "event", "--title", "Acme"]);
        assert!(found.contains(&"Alice  Martin,Bob".to_owned()));
        assert_eq!(found[found.len() - 2..], ["--folder", "/m"]);
    }

    #[test]
    fn goals_are_saved_without_losing_the_brief() {
        let goals = [
            Goal { text: " Close the date ".into(), covered: true },
            Goal { text: " ".into(), covered: false },
        ];
        let saved: Value =
            serde_json::from_slice(&with_goals(Some(br#"{"ok":true,"brief_md":"x"}"#), &goals)).unwrap();
        assert_eq!(
            saved,
            json!({"ok": true, "brief_md": "x", "goals": [{"text": "Close the date", "covered": true}]})
        );
        assert_eq!(goals_in(&json!({"goals": ["a", {"text": "b"}, 3]})).len(), 2);
        assert!(serde_json::from_slice::<Value>(&cleared()).unwrap()["goals"].as_array().unwrap().is_empty());
    }

    #[test]
    fn a_superseded_brief_is_dropped_and_cleared_from_disk() {
        let folder = Path::new("/m");
        let mut runs = BriefRuns::default();
        let first = runs.launch(folder);
        runs.supersede(folder);
        let second = runs.launch(folder);
        assert_eq!(runs.finish(folder, first, true), Finish { current: false, clear_file: false });
        assert!(runs.is_running(folder));
        assert_eq!(runs.finish(folder, second, false), Finish { current: true, clear_file: true });
        assert!(!runs.is_running(folder));
    }
}
