use crate::l10n::Phrase;
use crate::project::{self, Decision, Sample, State};
use crate::{archive, files, lock, phrase, project_guess};
use std::fs;
use std::path::Path;

pub const LIST: &str = "projects.json";

pub fn history(base: &Path, except: Option<&Path>) -> Vec<Sample> {
    let visible = files::names_in(base).into_iter().filter(|name| !name.starts_with('.'));
    visible
        .map(|name| base.join(name))
        .filter(|folder| Some(folder.as_path()) != except)
        .filter_map(|folder| project::sample(&archive::read(&folder)))
        .collect()
}

pub fn known(base: &Path) -> Vec<String> {
    project::read_list(&fs::read(base.join(LIST)).unwrap_or_default())
}

pub fn names(base: &Path) -> Vec<String> {
    project_guess::names(history(base, None), known(base))
}

pub fn add(raw: &str, base: &Path) -> Result<String, Phrase> {
    let name = project::name(raw).ok_or_else(|| phrase!("The project needs a name"))?;
    let mut listed = known(base);
    if let Some(already) = project::spelled(&listed, &name) {
        return Ok(already);
    }
    let name = project::spelled(&names(base), &name).unwrap_or(name);
    listed.push(name.clone());
    files::write_atomic(&base.join(LIST), &project::written_list(&listed))
        .map_err(|error| Phrase::verbatim(error.to_string()))?;
    Ok(name)
}

pub fn guess(folder: &Path, base: &Path, me: &str) -> State {
    let meeting = project::clues(&archive::read(folder));
    project_guess::guess(&meeting, history(base, Some(folder)), known(base), me)
}

pub fn assign(decision: &Decision, folder: &Path) -> Result<(), Phrase> {
    archive::update(folder, lock::DEFAULT_WAIT, |fields| project::assigned(fields, decision))
}
