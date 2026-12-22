use serde_json::{Value, json};
use std::fs;
use std::path::{Path, PathBuf};
use tacito_core::meta::Fields;
use tacito_core::project::{self, Clues, Decision, Reason, Sample, Source, State};
use tacito_core::{archive, files, project_guess, project_store};

const ACME: [&str; 3] = ["Alice Martin", "alice@acme.example", "Bob Chen"];
const GLOBEX: [&str; 3] = ["Carla Ruiz", "carla@globex.example", "Dan Ortiz"];

fn owned(names: &[&str]) -> Vec<String> {
    names.iter().map(|name| (*name).to_owned()).collect()
}

fn decided(project: Option<&str>, source: Source) -> Decision {
    Decision { project: project.map(str::to_owned), source }
}

fn meeting(title: &str, people: &[&str], series: Option<&str>) -> Clues {
    Clues { title: title.to_owned(), participants: owned(people), series: series.map(str::to_owned) }
}

fn sample(title: &str, people: &[&str], project: Option<&str>, day: usize) -> Sample {
    let mut clues = meeting(title, people, None);
    clues.participants.push("Sam Taylor".to_owned());
    let start = format!("2030-01-{day:02}T10:00:00+01:00");
    Sample { clues, decision: decided(project, Source::You), start }
}

fn weekly(project: &str, source: Source, day: usize) -> Sample {
    let mut sample = sample("Weekly sync", &ACME, Some(project), day);
    sample.clues.series = Some("S".to_owned());
    sample.decision.source = source;
    sample
}

fn next_weekly(history: Vec<Sample>) -> State {
    project_guess::guess(&meeting("Weekly sync", &ACME, Some("S")), history, Vec::new(), "")
}

fn fields(value: Value) -> Fields {
    value.as_object().unwrap().clone()
}

#[test]
fn a_decision_needs_a_source_except_in_older_meetings() {
    let read = |value| project::decision(&fields(value));
    assert_eq!(read(json!({})), None);
    assert_eq!(read(json!({ "project": "  " })), None);
    assert_eq!(read(json!({ "project_source": "guess" })), None);
    assert_eq!(read(json!({ "project": "Acme" })), Some(decided(Some("Acme"), Source::Imported)));
    let none = json!({ "project": null, "project_source": "you" });
    assert_eq!(read(none), Some(decided(None, Source::You)));
}

#[test]
fn an_assigned_project_writes_both_keys_and_keeps_the_rest() {
    let chosen = decided(Some(" Acme   Labs "), Source::Suggested);
    let meta = project::assigned(fields(json!({ "title": "Sync" })), &chosen);
    let expected = json!({ "title": "Sync", "project": "Acme Labs", "project_source": "suggested" });
    assert_eq!(Value::Object(meta.clone()), expected);
    let none = project::assigned(meta, &decided(None, Source::You));
    assert_eq!(none["project"], Value::Null);
    assert_eq!(project::decision(&none), Some(decided(None, Source::You)));
}

#[test]
fn a_sample_reads_the_title_the_people_and_the_series() {
    let meta = fields(json!({
        "title": "Sync",
        "participants": ["Alice"],
        "start": "2030-01-02T10:00:00+01:00",
        "event": { "id": "S1" },
        "project": "Acme",
        "project_source": "auto",
    }));
    let expected = Sample {
        clues: meeting("Sync", &["Alice"], Some("S1")),
        decision: decided(Some("Acme"), Source::Auto),
        start: "2030-01-02T10:00:00+01:00".to_owned(),
    };
    assert_eq!(project::sample(&meta), Some(expected));
    assert_eq!(project::sample(&fields(json!({ "title": "Sync" }))), None);
}

#[test]
fn a_list_reads_its_names_once_and_anything_else_is_empty() {
    assert_eq!(project::read_list(b""), owned(&[]));
    assert_eq!(project::read_list(b"[]"), owned(&[]));
    let repeated = br#"{"version": 1, "projects": ["acme", " Globex ", "ACME", "", "Initech"]}"#;
    assert_eq!(project::read_list(repeated), ["acme", "Globex", "Initech"]);
}

#[test]
fn no_history_asks_without_a_suggestion() {
    let guess = project_guess::guess(&meeting("Teams 9:12", &[], None), Vec::new(), Vec::new(), "");
    assert_eq!(guess, State { decision: None, names: Vec::new(), reason: None });
}

#[test]
fn the_same_series_three_times_is_assigned_alone() {
    let mut history: Vec<Sample> = (1..=3).map(|day| weekly("Acme", Source::You, day)).collect();
    history.push(sample("Roadmap", &GLOBEX, Some("Globex"), 4));
    let guess = next_weekly(history);
    assert_eq!(guess.decision, Some(decided(Some("Acme"), Source::Auto)));
    assert_eq!(guess.reason, Some(Reason::Series));
    assert_eq!(guess.names, ["Acme", "Globex"]);
}

#[test]
fn one_similar_meeting_is_only_suggested() {
    let history = vec![
        sample("Pricing and packages", &ACME, Some("Acme"), 1),
        sample("Roadmap", &GLOBEX, Some("Globex"), 2),
    ];
    let guess = project_guess::guess(&meeting("Contract call", &ACME, None), history, Vec::new(), "");
    assert_eq!(guess.decision, Some(decided(Some("Acme"), Source::Suggested)));
    assert_eq!(guess.reason, Some(Reason::Attendees));
}

#[test]
fn the_title_alone_can_suggest() {
    let history = vec![
        sample("Cerebrito backlog", &[], Some("Cerebrito"), 1),
        sample("Roadmap", &GLOBEX, Some("Globex"), 2),
    ];
    let guess = project_guess::guess(&meeting("Cerebrito backlog", &[], None), history, Vec::new(), "");
    assert_eq!(guess.decision, Some(decided(Some("Cerebrito"), Source::Suggested)));
    assert_eq!(guess.reason, Some(Reason::Title));
}

#[test]
fn a_tie_between_two_projects_asks() {
    let guess = next_weekly(vec![weekly("Acme", Source::You, 1), weekly("Northwind", Source::You, 2)]);
    assert_eq!(guess.decision, None);
    assert_eq!(guess.names, ["Northwind", "Acme"]);
}

#[test]
fn a_split_history_asks() {
    let projects = [Some("Acme"), Some("Globex"), None];
    let history = projects.into_iter().zip(1..).map(|(project, day)| sample("Sync", &ACME, project, day));
    let guess = project_guess::guess(&meeting("Sync", &ACME, None), history.collect(), Vec::new(), "");
    assert_eq!((guess.decision, guess.reason), (None, None));
}

#[test]
fn its_own_guesses_never_make_it_assign_alone() {
    for source in [Source::Suggested, Source::Auto] {
        let guess = next_weekly((1..=5).map(|day| weekly("Acme", source, day)).collect());
        assert_eq!(guess.decision, Some(decided(Some("Acme"), Source::Suggested)));
    }
}

#[test]
fn its_own_guesses_weigh_less_than_an_answer() {
    let mut history: Vec<Sample> = (1..=3).map(|day| weekly("Globex", Source::Auto, day)).collect();
    history.push(weekly("Acme", Source::You, 4));
    assert_eq!(next_weekly(history).decision, Some(decided(Some("Globex"), Source::Suggested)));
}

#[test]
fn having_no_project_is_learned_too() {
    let history = (1..=4).map(|day| {
        let mut sample = sample("Coffee chat", &["Eve Park"], None, day);
        sample.clues.series = Some("C".to_owned());
        sample
    });
    let next = meeting("Coffee chat", &["Eve Park"], Some("C"));
    let guess = project_guess::guess(&next, history.collect(), Vec::new(), "");
    assert_eq!(guess.decision, Some(decided(None, Source::Auto)));
}

#[test]
fn people_in_every_meeting_and_the_user_do_not_count() {
    let titles = ["Pricing", "Roadmap", "Hiring", "Budget"];
    let alone = |(title, day)| sample(title, &["Zed Lee"], Some(title), day);
    let history = titles.into_iter().zip(1..).map(alone);
    let next = meeting("Other", &["Sam Taylor", "Me Myself"], None);
    assert_eq!(project_guess::guess(&next, history.collect(), Vec::new(), "me myself").decision, None);
}

#[test]
fn names_go_by_likeness_then_by_use_then_by_the_list() {
    let history = vec![
        sample("Roadmap", &GLOBEX, Some("Globex"), 1),
        sample("Roadmap", &GLOBEX, Some("Globex"), 2),
        sample("Pricing", &ACME, Some("acme"), 3),
    ];
    let known = owned(&["Initech", "Acme"]);
    let next = meeting("Pricing", &ACME, None);
    let guess = project_guess::guess(&next, history.clone(), known.clone(), "");
    assert_eq!(guess.names, ["acme", "Globex", "Initech"]);
    assert_eq!(project_guess::names(history, known), ["Globex", "acme", "Initech"]);
}

#[test]
fn only_the_most_recent_history_counts() {
    let mut history: Vec<Sample> = (1..=3).map(|day| weekly("Old", Source::You, day)).collect();
    history.extend((0..300).map(|_| sample("Roadmap", &GLOBEX, Some("New"), 9)));
    let guess = next_weekly(history);
    assert_eq!(guess.decision, None);
    assert_eq!(guess.names, ["New"]);
}

fn saved(base: &Path, name: &str, meta: Value) -> PathBuf {
    let folder = base.join(name);
    files::create_private_folder(&folder).unwrap();
    archive::write(&fields(meta), &folder).unwrap();
    folder
}

fn saved_weekly(base: &Path, day: usize, project: Option<&str>) -> PathBuf {
    let mut meta = json!({
        "title": "Weekly sync",
        "participants": ["Alice Martin", "Bob Chen"],
        "start": format!("2030-01-0{day}T10:00:00+01:00"),
        "event": { "id": "S1" },
    });
    if let Some(project) = project {
        meta["project"] = json!(project);
        meta["project_source"] = json!("you");
    }
    saved(base, &format!("m{day}"), meta)
}

#[test]
fn the_history_is_the_other_meetings_with_a_decision() {
    let base = tempfile::tempdir().unwrap();
    let base = base.path();
    saved_weekly(base, 1, Some("Acme"));
    let skipped = saved_weekly(base, 2, Some("Acme"));
    saved_weekly(base, 3, None);
    saved(base, ".hidden", json!({ "project": "Hidden" }));
    fs::write(base.join("index.sqlite"), "x").unwrap();
    assert_eq!(project_store::history(base, None).len(), 2);
    let others = project_store::history(base, Some(&skipped));
    assert_eq!(others.len(), 1);
    assert_eq!(others[0].start, "2030-01-01T10:00:00+01:00");
}

#[test]
fn a_new_project_joins_the_list_once_with_the_spelling_already_used() {
    let base = tempfile::tempdir().unwrap();
    let base = base.path();
    assert_eq!(project_store::known(base), owned(&[]));
    assert_eq!(project_store::add("Initech", base).unwrap(), "Initech");
    assert_eq!(project_store::add("initech", base).unwrap(), "Initech");
    assert_eq!(project_store::add("   ", base).unwrap_err().english, "The project needs a name");
    saved_weekly(base, 1, Some("Acme"));
    assert_eq!(project_store::known(base), ["Initech"]);
    assert_eq!(project_store::names(base), ["Acme", "Initech"]);
    assert_eq!(project_store::add(" acme", base).unwrap(), "Acme");
    let written: Value = serde_json::from_slice(&fs::read(base.join(project_store::LIST)).unwrap()).unwrap();
    assert_eq!(written, json!({ "version": 1, "projects": ["Initech", "Acme"] }));
}

#[test]
fn the_guess_learns_from_the_series_and_is_written_in_the_meeting() {
    let base = tempfile::tempdir().unwrap();
    for day in 1..=3 {
        saved_weekly(base.path(), day, Some("Acme"));
    }
    let folder = saved_weekly(base.path(), 4, None);
    let guess = project_store::guess(&folder, base.path(), "Me");
    assert_eq!(guess.decision, Some(decided(Some("Acme"), Source::Auto)));
    project_store::assign(&guess.decision.unwrap(), &folder).unwrap();
    let meta = archive::read(&folder);
    assert_eq!((&meta["project"], &meta["project_source"]), (&json!("Acme"), &json!("auto")));
    assert_eq!(meta["title"], "Weekly sync");
}
