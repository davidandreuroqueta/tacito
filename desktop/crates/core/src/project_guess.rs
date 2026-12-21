use crate::project::{self, Clues, Decision, Reason, Sample, Source, State};
use crate::project_features::similarities;
use std::collections::BTreeMap;

const HISTORY_LIMIT: usize = 300;
const AUTO_CONFIDENCE: f64 = 0.85;
const AUTO_EVIDENCE: usize = 3;
const SUGGEST_CONFIDENCE: f64 = 0.5;
const SUGGEST_SIMILARITY: f64 = 0.25;
const EVIDENCE_SIMILARITY: f64 = 0.5;
const ANSWER_WEIGHT: f64 = 1.0;
const GUESS_WEIGHT: f64 = 0.5;

#[derive(Default)]
struct Tally {
    votes: f64,
    evidence: usize,
    best: f64,
    same_series: bool,
    people: f64,
    words: f64,
}

type Tallies = BTreeMap<Option<String>, Tally>;

pub fn guess(meeting: &Clues, history: Vec<Sample>, known: Vec<String>, me: &str) -> State {
    let mut recent = newest_first(history);
    recent.truncate(HISTORY_LIMIT);
    let names = every_name(&recent, known);
    let tallies = tallied(meeting, &recent, &names, me);
    let names = ranked(names, &recent, &tallies);
    match decided(tallies) {
        Some((decision, reason)) => State { decision: Some(decision), names, reason: Some(reason) },
        None => State { decision: None, names, reason: None },
    }
}

pub fn names(history: Vec<Sample>, known: Vec<String>) -> Vec<String> {
    let recent = newest_first(history);
    ranked(every_name(&recent, known), &recent, &Tallies::new())
}

fn newest_first(mut history: Vec<Sample>) -> Vec<Sample> {
    history.sort_by(|one, other| other.start.cmp(&one.start));
    history
}

fn every_name(recent: &[Sample], known: Vec<String>) -> Vec<String> {
    let used = recent.iter().filter_map(|sample| sample.decision.project.clone());
    project::merged(used.chain(known))
}

fn tallied(meeting: &Clues, recent: &[Sample], names: &[String], me: &str) -> Tallies {
    let mut tallies = Tallies::new();
    for (sample, similarity) in recent.iter().zip(similarities(meeting, recent, me)) {
        let total = similarity.total();
        if total <= 0.0 {
            continue;
        }
        let project = sample.decision.project.as_deref().and_then(|name| project::spelled(names, name));
        let answered = sample.decision.source.is_answer();
        let tally = tallies.entry(project).or_default();
        tally.votes += total * total * if answered { ANSWER_WEIGHT } else { GUESS_WEIGHT };
        tally.evidence += usize::from(answered && total >= EVIDENCE_SIMILARITY);
        tally.best = tally.best.max(total);
        tally.same_series |= similarity.same_series;
        tally.people = tally.people.max(similarity.people);
        tally.words = tally.words.max(similarity.words);
    }
    tallies
}

fn decided(tallies: Tallies) -> Option<(Decision, Reason)> {
    let total: f64 = tallies.values().map(|tally| tally.votes).sum();
    let best = tallies.values().map(|tally| tally.best).fold(0.0, f64::max);
    let mut leaders: Vec<(Option<String>, Tally)> = tallies.into_iter().collect();
    leaders.sort_by(|(_, one), (_, other)| other.votes.total_cmp(&one.votes));
    let tied = matches!(leaders.as_slice(), [(_, one), (_, other), ..] if one.votes == other.votes);
    let (project, tally) = leaders.into_iter().next().filter(|_| !tied)?;
    let confidence = tally.votes / total;
    let source = if confidence >= AUTO_CONFIDENCE && tally.evidence >= AUTO_EVIDENCE {
        Source::Auto
    } else if confidence >= SUGGEST_CONFIDENCE && best >= SUGGEST_SIMILARITY {
        Source::Suggested
    } else {
        return None;
    };
    let reason = if tally.same_series {
        Reason::Series
    } else if tally.people >= tally.words {
        Reason::Attendees
    } else {
        Reason::Title
    };
    Some((Decision { project, source }, reason))
}

fn ranked(names: Vec<String>, recent: &[Sample], tallies: &Tallies) -> Vec<String> {
    let mut uses: BTreeMap<String, (usize, usize)> = BTreeMap::new();
    for (index, sample) in recent.iter().enumerate() {
        if let Some(project) = &sample.decision.project {
            uses.entry(project.to_lowercase()).or_insert((0, index)).0 += 1;
        }
    }
    let mut rows: Vec<(f64, usize, usize, String)> = names
        .into_iter()
        .map(|name| {
            let (used, last) = uses.get(&name.to_lowercase()).copied().unwrap_or((0, usize::MAX));
            let project = Some(name);
            let votes = tallies.get(&project).map_or(0.0, |tally| tally.votes);
            (votes, used, last, project.unwrap_or_default())
        })
        .collect();
    rows.sort_by(|one, other| other.0.total_cmp(&one.0).then(other.1.cmp(&one.1)).then(one.2.cmp(&other.2)));
    rows.into_iter().map(|(.., name)| name).collect()
}
