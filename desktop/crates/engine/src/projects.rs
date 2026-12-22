use crate::engine::Engine;
use serde_json::{Value, json};
use std::path::{Path, PathBuf};
use tacito_core::commands::{self, Lane};
use tacito_core::l10n::Phrase;
use tacito_core::process::Cancellation;
use tacito_core::project::{self, Decision, Source, State};
use tacito_core::{archive, log, phrase, project_store};

impl Engine {
    pub fn guess_project(&mut self, folder: &Path, then: impl FnOnce(&mut Engine, State) + Send + 'static) {
        let (folder, me) = (folder.to_path_buf(), self.config.me.clone());
        self.work(Lane::Files, move || guessed(&folder, &me), then);
    }

    pub fn choose_project(
        &mut self,
        folder: PathBuf,
        choice: impl FnOnce(&Path) -> Result<Option<String>, Phrase> + Send + 'static,
        then: impl FnOnce(&mut Engine, Result<Value, Phrase>) + Send + 'static,
    ) {
        let target = folder.clone();
        let save = move || chosen(&target, choice);
        self.work(Lane::Files, save, move |engine, saved| {
            let answer = match saved {
                Ok(state) => {
                    log!("project: chosen by the user");
                    engine.tell("project", json!({"folder": folder, "project": state}));
                    engine.index_project(&folder);
                    Ok(json!(state))
                }
                Err(problem) => {
                    log!("project: not saving the choice: {}", problem.english);
                    Err(phrase!("I could not save the project: %@", &problem))
                }
            };
            then(engine, answer);
        });
    }

    fn index_project(&mut self, folder: &Path) {
        let command = commands::notes_changed(&folder.display().to_string());
        self.ask_pipeline(command, Cancellation::default(), |engine, done| match done {
            Ok(_) => engine.refresh_recent(),
            Err(problem) => log!("project: reindex failed: {}", problem.english),
        });
    }
}

pub fn names(folder: &Path) -> Value {
    json!(project_store::names(base_of(folder)))
}

fn guessed(folder: &Path, me: &str) -> State {
    let base = base_of(folder);
    let answered = project::decision(&archive::read(folder)).filter(|decision| decision.source.is_answer());
    if answered.is_some() {
        return State { decision: answered, names: project_store::names(base), reason: None };
    }
    let guess = project_store::guess(folder, base, me);
    let Some(decision) = &guess.decision else {
        log!("project: no guess among {} known projects", guess.names.len());
        return guess;
    };
    match project_store::assign(decision, folder) {
        Ok(()) => {
            log!("project: {:?} among {} known projects", decision.source, guess.names.len());
            guess
        }
        Err(problem) => {
            log!("project: not saving the guess: {}", problem.english);
            State { decision: None, names: guess.names, reason: None }
        }
    }
}

fn chosen(
    folder: &Path,
    choice: impl FnOnce(&Path) -> Result<Option<String>, Phrase>,
) -> Result<State, Phrase> {
    let base = base_of(folder);
    let decision = Decision { project: choice(base)?, source: Source::You };
    project_store::assign(&decision, folder)?;
    Ok(State { decision: Some(decision), names: project_store::names(base), reason: None })
}

fn base_of(folder: &Path) -> &Path {
    folder.parent().unwrap_or(folder)
}
