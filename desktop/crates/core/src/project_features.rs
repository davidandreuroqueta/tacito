use crate::project::{self, Clues, Sample};
use icu_normalizer::DecomposingNormalizerBorrowed;
use std::collections::{BTreeMap, BTreeSet};
use std::ops::RangeInclusive;

const ACCENTS: RangeInclusive<char> = '\u{300}'..='\u{36f}';
const APPS: [&str; 8] = ["teams", "zoom", "meet", "slack", "webex", "facetime", "browser", "manual"];
const COMMON_SHARE: f64 = 0.5;
const COMMON_MINIMUM: usize = 4;
const PEOPLE_SHARE: f64 = 0.65;
const WORDS_SHARE: f64 = 0.35;

type Tokens = BTreeSet<String>;

pub struct Similarity {
    pub same_series: bool,
    pub people: f64,
    pub words: f64,
}

impl Similarity {
    pub fn total(&self) -> f64 {
        if self.same_series { 1.0 } else { PEOPLE_SHARE * self.people + WORDS_SHARE * self.words }
    }
}

pub fn similarities(meeting: &Clues, history: &[Sample], me: &str) -> Vec<Similarity> {
    let everyone: Vec<Tokens> = history.iter().map(|sample| people(&sample.clues)).collect();
    let ignored = ignored(&everyone, me);
    let known_people = everyone.iter().map(|people| people - &ignored).collect();
    let known_words = history.iter().map(|sample| words(&sample.clues.title)).collect();
    let by_people = overlaps(&(&people(meeting) - &ignored), known_people);
    let by_words = overlaps(&words(&meeting.title), known_words);
    history
        .iter()
        .zip(by_people.into_iter().zip(by_words))
        .map(|(sample, (people, words))| Similarity {
            same_series: meeting.series.is_some() && sample.clues.series == meeting.series,
            people,
            words,
        })
        .collect()
}

fn overlaps(tokens: &Tokens, known: Vec<Tokens>) -> Vec<f64> {
    let total = known.len() as f64 + 1.0;
    let weights: BTreeMap<&String, f64> = counted(&known)
        .into_iter()
        .map(|(token, count)| (token, (total / count as f64).ln() + 1.0))
        .collect();
    let unseen = weights.values().copied().fold(1.0, f64::max);
    let weigh = |token: &String| weights.get(token).copied().unwrap_or(unseen);
    known
        .iter()
        .map(|other| {
            let shared: f64 = other.intersection(tokens).map(weigh).sum();
            let all: f64 = other.union(tokens).map(weigh).sum();
            if shared > 0.0 { shared / all } else { 0.0 }
        })
        .collect()
}

fn counted(sets: &[Tokens]) -> BTreeMap<&String, usize> {
    let mut counts = BTreeMap::new();
    for token in sets.iter().flatten() {
        *counts.entry(token).or_default() += 1;
    }
    counts
}

fn ignored(everyone: &[Tokens], me: &str) -> Tokens {
    let limit = everyone.len() as f64 * COMMON_SHARE;
    let common = counted(everyone)
        .into_iter()
        .filter(|(_, count)| everyone.len() >= COMMON_MINIMUM && *count as f64 > limit)
        .map(|(token, _)| token.clone());
    common.chain(person(me)).collect()
}

fn people(clues: &Clues) -> Tokens {
    clues.participants.iter().filter_map(|name| person(name)).collect()
}

fn person(raw: &str) -> Option<String> {
    project::name(&folded(raw))
}

fn words(title: &str) -> Tokens {
    folded(title)
        .split(|letter: char| !letter.is_alphanumeric())
        .filter(|word| is_telling(word))
        .map(str::to_owned)
        .collect()
}

fn is_telling(word: &str) -> bool {
    word.chars().count() > 2 && !word.chars().all(char::is_numeric) && !APPS.contains(&word)
}

fn folded(text: &str) -> String {
    let decomposed = DecomposingNormalizerBorrowed::new_nfd().normalize(text);
    let plain: String = decomposed.chars().filter(|letter| !ACCENTS.contains(letter)).collect();
    plain.to_lowercase()
}

#[cfg(test)]
mod tests {
    use super::{person, words};

    #[test]
    fn words_drop_apps_numbers_and_short_words() {
        let found = words("Teams 9:12 · Revisión de Pinvest QA");
        assert_eq!(found.into_iter().collect::<Vec<_>>(), ["pinvest", "revision"]);
    }

    #[test]
    fn a_person_is_the_same_without_accents_or_capitals() {
        assert_eq!(person("  Álvaro   GÓMEZ ").as_deref(), Some("alvaro gomez"));
        assert_eq!(person("   "), None);
    }
}
