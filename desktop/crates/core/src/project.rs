use crate::meta::{self, Fields};
use crate::text;
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use std::collections::BTreeSet;

const LIST_VERSION: u64 = 1;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Source {
    You,
    Suggested,
    Auto,
    Imported,
}

impl Source {
    pub fn is_answer(self) -> bool {
        matches!(self, Source::You | Source::Imported)
    }
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
pub struct Decision {
    pub project: Option<String>,
    pub source: Source,
}

impl Decision {
    pub fn title(&self) -> String {
        self.project.clone().unwrap_or_else(|| text!("No project"))
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum Reason {
    Series,
    Attendees,
    Title,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
pub struct State {
    pub decision: Option<Decision>,
    pub names: Vec<String>,
    pub reason: Option<Reason>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Clues {
    pub title: String,
    pub participants: Vec<String>,
    pub series: Option<String>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Sample {
    pub clues: Clues,
    pub decision: Decision,
    pub start: String,
}

pub fn decision(fields: &Fields) -> Option<Decision> {
    let project = meta::text_of(fields, "project").and_then(name);
    let written = fields.get("project_source").and_then(|source| Source::deserialize(source).ok());
    let source = written.or(project.as_ref().map(|_| Source::Imported))?;
    Some(Decision { project, source })
}

pub fn assigned(mut fields: Fields, decision: &Decision) -> Fields {
    let project = decision.project.as_deref().and_then(name);
    fields.insert("project".to_owned(), json!(project));
    fields.insert("project_source".to_owned(), json!(decision.source));
    fields
}

pub fn clues(fields: &Fields) -> Clues {
    let participants = fields.get("participants").and_then(|people| Vec::deserialize(people).ok());
    let series = fields.get("event").and_then(|event| event.get("id")).and_then(Value::as_str);
    Clues {
        title: meta::text_of(fields, "title").unwrap_or_default().to_owned(),
        participants: participants.unwrap_or_default(),
        series: series.map(str::to_owned),
    }
}

pub fn sample(fields: &Fields) -> Option<Sample> {
    let start = meta::text_of(fields, "start").unwrap_or_default().to_owned();
    decision(fields).map(|decision| Sample { clues: clues(fields), decision, start })
}

pub fn name(raw: &str) -> Option<String> {
    let clean = raw.split_whitespace().collect::<Vec<_>>().join(" ");
    (!clean.is_empty()).then_some(clean)
}

pub fn merged(names: impl IntoIterator<Item = String>) -> Vec<String> {
    let mut seen = BTreeSet::new();
    names.into_iter().filter_map(|raw| name(&raw)).filter(|name| seen.insert(name.to_lowercase())).collect()
}

pub fn spelled(names: &[String], name: &str) -> Option<String> {
    names.iter().find(|known| known.to_lowercase() == name.to_lowercase()).cloned()
}

pub fn read_list(data: &[u8]) -> Vec<String> {
    let list: Value = serde_json::from_slice(data).unwrap_or_default();
    let projects = list.get("projects").and_then(|projects| Vec::deserialize(projects).ok());
    merged(projects.unwrap_or_default())
}

pub fn written_list(projects: &[String]) -> Vec<u8> {
    let list = json!({ "version": LIST_VERSION, "projects": projects });
    serde_json::to_vec_pretty(&list).unwrap_or_default()
}
