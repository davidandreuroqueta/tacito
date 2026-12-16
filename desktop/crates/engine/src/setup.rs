use crate::engine::Engine;
use serde_json::{Value, json};
use std::ffi::OsString;
use std::fs;
use std::io;
use std::path::{Path, PathBuf};
use std::time::Duration;
use tacito_core::commands::Lane;
use tacito_core::l10n::Phrase;
use tacito_core::platform::{self, Folders};
use tacito_core::process::{self, Cancellation, Request};
use tacito_core::{files, log, phrase};

const DOWNLOAD_LIMIT: Duration = Duration::from_secs(3600);
const STEP_LIMIT: Duration = Duration::from_secs(120);
const SOURCES: [&str; 2] = ["pipeline", "plugins"];
const LEFT_OUT: [&str; 5] = ["tests", ".venv", "__pycache__", ".mypy_cache", ".ruff_cache"];

struct Setup {
    sources: PathBuf,
    runtime: PathBuf,
    config: PathBuf,
    uv: PathBuf,
    log: PathBuf,
}

impl Setup {
    fn prepare(folders: &Folders) -> Result<Setup, Phrase> {
        let sources = platform::resources()
            .filter(|folder| folder.join("pipeline").join("pyproject.toml").exists())
            .ok_or_else(|| phrase!("The pipeline files are missing from the installation"))?;
        let uv = platform::find_program("uv", &folders.home)
            .ok_or_else(|| phrase!("uv is missing: install it first (see the installation guide)"))?;
        Ok(Setup {
            sources,
            runtime: folders.data.join("runtime"),
            config: folders.config_file(),
            uv,
            log: folders.data.join("logs").join("setup.log"),
        })
    }

    fn python(&self) -> PathBuf {
        let environment = self.runtime.join("pipeline").join(".venv");
        if cfg!(windows) {
            environment.join("Scripts").join("python.exe")
        } else {
            environment.join("bin").join("python")
        }
    }

    fn copy(&self) -> io::Result<()> {
        files::create_private_folder(&self.runtime)?;
        if let Some(logs) = self.log.parent() {
            files::create_private_folder(logs)?;
        }
        for name in SOURCES {
            let target = self.runtime.join(name);
            let package = if name == "pipeline" { target.join("tacito") } else { target.clone() };
            if package.exists() {
                fs::remove_dir_all(&package)?;
            }
            copy_folder(&self.sources.join(name), &target)?;
        }
        Ok(())
    }

    fn step(
        &self,
        program: &Path,
        arguments: &[OsString],
        limit: Duration,
        cancellation: &Cancellation,
    ) -> Result<(), Phrase> {
        let mut request = Request::new(program, &[], limit);
        request.arguments = arguments.to_vec();
        request.log_file = Some(self.log.clone());
        let output = process::run(&request, cancellation).map_err(|failure| failure.phrase())?;
        if output.code == 0 {
            return Ok(());
        }
        Err(phrase!("The setup failed; see %@", self.log.display().to_string()))
    }

    fn run(&self, cancellation: &Cancellation) -> Result<(), Phrase> {
        self.copy().map_err(|error| Phrase::verbatim(error.to_string()))?;
        let project = self.runtime.join("pipeline").into_os_string();
        let sync = ["sync", "--no-dev", "--locked", "--project"].map(OsString::from);
        let sync: Vec<OsString> = sync.into_iter().chain([project]).collect();
        self.step(&self.uv, &sync, DOWNLOAD_LIMIT, cancellation)?;
        let python = self.python();
        let install = ["-I", "-m", "tacito.install_config"].map(OsString::from);
        let migrate: Vec<OsString> = install.iter().cloned().chain(["migrate".into()]).collect();
        if let Err(problem) = self.step(&python, &migrate, STEP_LIMIT, cancellation) {
            log!("setup: the old configuration was not migrated: {}", problem.english);
        }
        let set: Vec<OsString> = install
            .into_iter()
            .chain([
                "set-python".into(),
                self.config.clone().into_os_string(),
                python.clone().into_os_string(),
            ])
            .collect();
        self.step(&python, &set, STEP_LIMIT, cancellation)
    }
}

fn copy_folder(source: &Path, target: &Path) -> io::Result<()> {
    fs::create_dir_all(target)?;
    for entry in fs::read_dir(source)? {
        let entry = entry?;
        let name = entry.file_name();
        if LEFT_OUT.iter().any(|left_out| name == *left_out) {
            continue;
        }
        let destination = target.join(&name);
        if entry.file_type()?.is_dir() {
            copy_folder(&entry.path(), &destination)?;
        } else {
            fs::copy(entry.path(), &destination)?;
        }
    }
    Ok(())
}

impl Engine {
    pub fn set_up_pipeline(
        &mut self,
        then: impl FnOnce(&mut Engine, Result<Value, Phrase>) + Send + 'static,
    ) {
        let setup = match Setup::prepare(&self.folders) {
            Ok(setup) if self.setup.is_none() => setup,
            Ok(_) => return,
            Err(problem) => {
                then(self, Err(problem));
                return;
            }
        };
        log!("setup: preparing the pipeline environment");
        let cancellation = Cancellation::default();
        self.setup = Some(cancellation.clone());
        self.work(
            Lane::Setup,
            move || setup.run(&cancellation),
            move |engine, done| {
                engine.setup = None;
                engine.reload_config();
                match &done {
                    Ok(()) => {
                        log!("setup: the pipeline is ready");
                        engine.last_error.clear();
                        engine.retry_pending();
                        engine.refresh_recent();
                    }
                    Err(problem) => log!("setup: {}", problem.english),
                }
                then(engine, done.map(|()| json!({"ready": true})));
            },
        );
    }
}

#[cfg(test)]
mod tests {
    use super::copy_folder;
    use std::fs;

    #[test]
    fn tests_and_caches_are_not_copied() {
        let folder = tempfile::tempdir().unwrap();
        let source = folder.path().join("source");
        fs::create_dir_all(source.join("tacito")).unwrap();
        fs::create_dir_all(source.join("tests")).unwrap();
        fs::write(source.join("tacito").join("cli.py"), "x").unwrap();
        fs::write(source.join("tests").join("test.py"), "x").unwrap();
        let target = folder.path().join("target");
        copy_folder(&source, &target).unwrap();
        assert!(target.join("tacito").join("cli.py").exists());
        assert!(!target.join("tests").exists());
    }
}
