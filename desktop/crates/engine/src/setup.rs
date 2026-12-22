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
const SAMPLE: &str = "config.example.json";
const VERSION: &str = "version";
const PYTHON_PLACEHOLDER: &str = "\"__PYTHON__\"";
const LEFT_OUT: [&str; 5] = ["tests", ".venv", "__pycache__", ".mypy_cache", ".ruff_cache"];

struct Setup {
    sources: PathBuf,
    runtime: PathBuf,
    config: PathBuf,
    uv: PathBuf,
    log: PathBuf,
    version: String,
}

pub fn runtime(folders: &Folders) -> PathBuf {
    folders.data.join("runtime")
}

pub fn installed_version(runtime: &Path) -> Option<String> {
    fs::read_to_string(runtime.join(VERSION)).ok()
}

impl Setup {
    fn prepare(folders: &Folders, version: &str) -> Result<Setup, Phrase> {
        let sources = platform::resources()
            .filter(|folder| folder.join("pipeline").join("pyproject.toml").exists())
            .ok_or_else(|| phrase!("The pipeline files are missing from the installation"))?;
        let uv = platform::find_program("uv", &folders.home)
            .ok_or_else(|| phrase!("uv is missing: install it first (see the installation guide)"))?;
        Ok(Setup {
            sources,
            runtime: runtime(folders),
            config: folders.config_file(),
            uv,
            log: folders.data.join("logs").join("setup.log"),
            version: version.to_owned(),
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
        match fs::remove_file(self.runtime.join(VERSION)) {
            Err(error) if error.kind() != io::ErrorKind::NotFound => return Err(error),
            _ => {}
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

    fn first_config(&self, python: &Path) -> io::Result<()> {
        let sample = fs::read_to_string(self.sources.join(SAMPLE))?;
        let python = json!(python.display().to_string()).to_string();
        if let Some(folder) = self.config.parent() {
            files::create_private_folder(folder)?;
        }
        let filled = sample.replace(PYTHON_PLACEHOLDER, &python);
        files::write_atomic(&self.config, filled.as_bytes())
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
        self.point_configuration(&self.python(), cancellation)?;
        files::write_atomic(&self.runtime.join(VERSION), self.version.as_bytes())
            .map_err(|error| Phrase::verbatim(error.to_string()))
    }

    fn point_configuration(&self, python: &Path, cancellation: &Cancellation) -> Result<(), Phrase> {
        if !self.config.exists() {
            return self.first_config(python).map_err(|error| Phrase::verbatim(error.to_string()));
        }
        let point = ["-I", "-m", "tacito.install_config", "set-python"].map(OsString::from);
        let paths = [self.config.clone().into_os_string(), python.as_os_str().to_owned()];
        let set: Vec<OsString> = point.into_iter().chain(paths).collect();
        self.step(python, &set, STEP_LIMIT, cancellation)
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

pub fn set_up(folders: &Folders, version: &str) -> Result<(), Phrase> {
    Setup::prepare(folders, version)?.run(&Cancellation::default())
}

impl Engine {
    pub fn set_up_pipeline(
        &mut self,
        then: impl FnOnce(&mut Engine, Result<Value, Phrase>) + Send + 'static,
    ) {
        let setup = match Setup::prepare(&self.folders, &self.version) {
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
                if engine.quitting.is_some() {
                    return;
                }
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

#[cfg(all(test, unix))]
mod runs {
    use super::{SAMPLE, Setup, installed_version};
    use serde_json::{Value, json};
    use std::fs;
    use std::os::unix::fs::PermissionsExt;
    use std::path::{Path, PathBuf};
    use tacito_core::process::Cancellation;

    const INSTALLER: &str = r#"echo "uv $*" >> "$0.log"
mkdir -p "$5/.venv/bin"
printf '#!/bin/sh\necho "python $*" >> "%s.log"\n' "$0" > "$5/.venv/bin/python"
chmod +x "$5/.venv/bin/python"
"#;

    fn setup(folder: &Path, script: &str) -> Setup {
        let sources = folder.join("sources");
        for (name, file) in [("pipeline/tacito", "cli.py"), ("plugins/slack", "plugin.json")] {
            fs::create_dir_all(sources.join(name)).unwrap();
            fs::write(sources.join(name).join(file), "new").unwrap();
        }
        fs::write(sources.join(SAMPLE), r#"{"me": "Me", "python": "__PYTHON__"}"#).unwrap();
        let uv: PathBuf = folder.join("uv");
        fs::write(&uv, format!("#!/bin/sh\n{script}")).unwrap();
        fs::set_permissions(&uv, fs::Permissions::from_mode(0o755)).unwrap();
        Setup {
            sources,
            runtime: folder.join("data").join("runtime"),
            config: folder.join("config.json"),
            uv,
            log: folder.join("data").join("logs").join("setup.log"),
            version: "1.2.3".into(),
        }
    }

    #[test]
    fn the_environment_is_built_and_the_configuration_points_at_it() {
        let folder = tempfile::tempdir().unwrap();
        let setup = setup(folder.path(), INSTALLER);
        let old = setup.runtime.join("pipeline").join("tacito").join("removed.py");
        fs::create_dir_all(old.parent().unwrap()).unwrap();
        fs::write(&old, "old").unwrap();
        fs::write(&setup.config, "{}").unwrap();
        assert_eq!(setup.run(&Cancellation::default()), Ok(()));
        assert!(!old.exists());
        assert!(setup.runtime.join("plugins").join("slack").join("plugin.json").exists());
        let ran = fs::read_to_string(folder.path().join("uv.log")).unwrap();
        let project = setup.runtime.join("pipeline");
        let expected = [
            format!("uv sync --no-dev --locked --project {}", project.display()),
            format!(
                "python -I -m tacito.install_config set-python {} {}",
                setup.config.display(),
                setup.python().display()
            ),
        ];
        assert_eq!(ran.lines().collect::<Vec<_>>(), expected);
        assert_eq!(installed_version(&setup.runtime).as_deref(), Some("1.2.3"));
    }

    #[test]
    fn a_new_computer_gets_its_first_configuration() {
        let folder = tempfile::tempdir().unwrap();
        let mut setup = setup(folder.path(), INSTALLER);
        setup.config = folder.path().join("settings").join("config.json");
        assert_eq!(setup.run(&Cancellation::default()), Ok(()));
        let written: Value = serde_json::from_slice(&fs::read(&setup.config).unwrap()).unwrap();
        assert_eq!(written, json!({"me": "Me", "python": setup.python().display().to_string()}));
    }

    #[test]
    fn a_failed_download_names_its_log() {
        let folder = tempfile::tempdir().unwrap();
        let setup = setup(folder.path(), "echo no network >&2\nexit 2\n");
        fs::create_dir_all(&setup.runtime).unwrap();
        fs::write(setup.runtime.join("version"), "1.2.2").unwrap();
        let problem = setup.run(&Cancellation::default()).unwrap_err();
        assert!(problem.english.starts_with("The setup failed; see "), "{}", problem.english);
        assert!(fs::read_to_string(&setup.log).unwrap().contains("no network"));
        assert_eq!(installed_version(&setup.runtime), None);
    }
}
