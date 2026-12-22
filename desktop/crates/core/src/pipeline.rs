use crate::l10n::{Phrase, language};
use crate::platform::{self, Folders};
use crate::process::{self, Cancellation, Output, Request};
use crate::{log, phrase};
use std::env;
use std::path::PathBuf;
use std::time::Duration;

pub const PROCESS_LIMIT: Duration = Duration::from_secs(8 * 3600);

#[derive(Clone, Debug)]
pub struct Pipeline {
    pub python: PathBuf,
    pub environment: Vec<(String, String)>,
}

impl Pipeline {
    pub fn new(python: PathBuf, folders: &Folders) -> Pipeline {
        let path = platform::search_path(&folders.home, env::var("PATH").ok().as_deref());
        let fixed = [("PATH", path.as_str()), ("PYTHONUNBUFFERED", "1"), ("PYTHONUTF8", "1")];
        let environment =
            fixed.iter().map(|(name, value)| ((*name).to_owned(), (*value).to_owned())).collect();
        Pipeline { python, environment }
    }

    pub fn request(&self, arguments: &[String], limit: Duration) -> Request {
        let mut all = invocation();
        all.extend_from_slice(arguments);
        let mut request = Request::new(&self.python, &all, limit);
        request.environment.clone_from(&self.environment);
        request.environment.push(("TACITO_UI_LANGUAGE".into(), language().code().into()));
        request
    }
}

pub fn invocation() -> Vec<String> {
    ["-I", "-m", "tacito"].map(str::to_owned).to_vec()
}

pub fn run<T>(
    name: &str,
    request: &Request,
    cancellation: &Cancellation,
    interpret: impl FnOnce(&Output) -> Result<T, Phrase>,
) -> Result<T, Phrase> {
    let launched = process::run(request, cancellation);
    let (result, details) = match &launched {
        Ok(output) => (interpret(output), output.errors.as_str()),
        Err(failure) => (Err(failure.phrase()), ""),
    };
    match (&result, &launched) {
        (Ok(_), Ok(output)) => log!("{name}: ok in {:.1} s", output.duration.as_secs_f64()),
        (Err(failure), _) if details.is_empty() => log!("{name}: failed: {}", failure.english),
        (Err(failure), _) => log!("{name}: failed: {} · {details}", failure.english),
        (Ok(_), Err(_)) => {}
    }
    result
}

pub fn succeeded(output: &Output) -> Result<(), Phrase> {
    if output.code == 0 {
        return Ok(());
    }
    Err(phrase!("code %d: %@", i64::from(output.code), &output.errors))
}

#[cfg(all(test, unix))]
mod tests {
    use super::{Pipeline, run, succeeded};
    use crate::l10n::language;
    use crate::platform::{Folders, System};
    use crate::process::Cancellation;
    use crate::reply;
    use std::fs;
    use std::os::unix::fs::PermissionsExt;
    use std::path::{Path, PathBuf};
    use std::time::Duration;

    fn fake_python(folder: &Path, script: &str) -> Pipeline {
        let path = folder.join("python");
        fs::write(&path, format!("#!/bin/sh\n{script}\n")).unwrap();
        fs::set_permissions(&path, fs::Permissions::from_mode(0o755)).unwrap();
        Pipeline::new(path, &Folders::of(System::Linux, &|_| Some("/home/sam".into())))
    }

    #[test]
    fn the_package_runs_isolated_and_with_the_local_programs() {
        let folder = tempfile::tempdir().unwrap();
        let script =
            r#"printf '{"ok": true, "said": "%s %s %s"}\n' "$*" "${PATH%%:*}" "$TACITO_UI_LANGUAGE""#;
        let pipeline = fake_python(folder.path(), script);
        let request = pipeline.request(&["list".into()], Duration::from_secs(10));
        let answer = run("list", &request, &Cancellation::default(), |out| reply::parse(&out.text, out.code));
        let expected = format!("-I -m tacito list /home/sam/.local/bin {}", language().code());
        assert_eq!(answer.unwrap()["said"], expected);
    }

    #[test]
    fn failures_carry_the_reason() {
        let folder = tempfile::tempdir().unwrap();
        let pipeline = fake_python(folder.path(), "echo broken >&2; exit 3");
        let request = pipeline.request(&[], Duration::from_secs(10));
        let failure = run("index", &request, &Cancellation::default(), succeeded).unwrap_err();
        assert_eq!(failure.english, "code 3: broken");
        let missing = Pipeline { python: PathBuf::from("/nowhere/python"), environment: Vec::new() };
        let request = missing.request(&[], Duration::from_secs(10));
        let failure = run("index", &request, &Cancellation::default(), succeeded).unwrap_err();
        assert!(failure.english.starts_with("the pipeline does not start"));
    }
}
