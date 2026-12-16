use crate::desktop::{Facts, Reach};
use crate::engine::Engine;
use serde_json::{Value, json};
use tacito_core::l10n::Phrase;
use tacito_core::text;

pub fn notifications_work(facts: &Facts) -> bool {
    facts.notifications == Reach::Works
}

fn row(id: &str, state: &str, note: Option<String>) -> Value {
    json!({"id": id, "state": state, "note": note})
}

fn reach(id: &str, reach: &Reach) -> Value {
    match reach {
        Reach::Works => row(id, "allowed", None),
        Reach::Missing(problem) => row(id, "denied", Some(problem.text.clone())),
    }
}

impl Engine {
    pub fn checks(&self) -> Value {
        let facts = self.desktop.facts();
        let problems: Vec<Phrase> =
            [self.config_problem.clone(), self.pipeline_problem()].into_iter().flatten().collect();
        let pipeline = match problems.as_slice() {
            [] => row("pipeline", "allowed", None),
            problems => {
                let texts: Vec<&str> = problems.iter().map(|problem| problem.text.as_str()).collect();
                row("pipeline", "denied", Some(texts.join(" · ")))
            }
        };
        let sound = match &self.sound_problem {
            Some(problem) => row("audio", "denied", Some(problem.text.clone())),
            None => row("audio", "allowed", None),
        };
        let calendar = match (self.config.use_calendar, self.agenda.sources.is_empty()) {
            (false, _) => row("calendar", "disabled", None),
            (true, true) => {
                row("calendar", "undecided", Some(text!("Add your calendar in Settings › Recording")))
            }
            (true, false) => match self.agenda.problems.values().next() {
                Some(problem) => row("calendar", "denied", Some(problem.clone())),
                None => row("calendar", "allowed", None),
            },
        };
        json!([
            pipeline,
            sound,
            calendar,
            reach("notifications", &facts.notifications),
            reach("shortcut", &facts.shortcut),
            reach("tray", &facts.tray),
            reach("screen", &facts.screen),
        ])
    }
}
