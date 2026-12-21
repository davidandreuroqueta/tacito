use crate::l10n::Phrase;
use crate::phrase;
use std::collections::BTreeMap;
use std::ffi::OsString;
use std::fs::{File, OpenOptions};
use std::io::{self, Read, Write};
use std::path::PathBuf;
use std::process::{Child, Command, ExitStatus, Stdio};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::mpsc::{self, Receiver, RecvTimeoutError, Sender};
use std::sync::{Arc, Mutex, MutexGuard, PoisonError};
use std::thread;
use std::time::{Duration, Instant};

const MOST_CAPTURED_BYTES: u64 = 4_000_000;
const LONGEST_ERRORS: usize = 300;
const DRAIN_LIMIT: Duration = Duration::from_secs(1);

#[derive(Clone, Debug)]
pub struct Request {
    pub program: PathBuf,
    pub arguments: Vec<OsString>,
    pub environment: Vec<(String, String)>,
    pub timeout: Duration,
    pub input: Option<Vec<u8>>,
    pub log_file: Option<PathBuf>,
    pub kill_grace: Duration,
}

impl Request {
    pub fn new(program: impl Into<PathBuf>, arguments: &[String], timeout: Duration) -> Request {
        Request {
            program: program.into(),
            arguments: arguments.iter().map(OsString::from).collect(),
            environment: Vec::new(),
            timeout,
            input: None,
            log_file: None,
            kill_grace: Duration::from_secs(3),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Output {
    pub text: String,
    pub errors: String,
    pub code: i32,
    pub duration: Duration,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Failure {
    CannotStart(String),
    TimedOut(Duration),
    Cancelled,
}

impl Failure {
    pub fn phrase(&self) -> Phrase {
        match self {
            Failure::CannotStart(reason) => phrase!("the pipeline does not start: %@", reason),
            Failure::TimedOut(limit) => phrase!("did not answer in %lld s", limit.as_secs() as i64),
            Failure::Cancelled => phrase!("cancelled"),
        }
    }
}

#[derive(Clone, Default)]
pub struct Cancellation {
    cancelled: Arc<AtomicBool>,
    running: Arc<Mutex<BTreeMap<u32, Sender<Finished>>>>,
}

enum Finished {
    Exited(io::Result<ExitStatus>),
    Cancelled,
}

impl Cancellation {
    pub fn cancel(&self) {
        self.cancelled.store(true, Ordering::SeqCst);
        for sender in self.running().values() {
            let _ = sender.send(Finished::Cancelled);
        }
    }

    fn running(&self) -> MutexGuard<'_, BTreeMap<u32, Sender<Finished>>> {
        self.running.lock().unwrap_or_else(PoisonError::into_inner)
    }

    pub fn is_cancelled(&self) -> bool {
        self.cancelled.load(Ordering::SeqCst)
    }
}

pub fn run(request: &Request, cancellation: &Cancellation) -> Result<Output, Failure> {
    let cannot_start = |error: io::Error| Failure::CannotStart(error.to_string());
    let started = Instant::now();
    let mut command = command_for(request).map_err(cannot_start)?;
    let mut child = command.spawn().map_err(cannot_start)?;
    drop(command);
    if let (Some(input), Some(mut stdin)) = (request.input.clone(), child.stdin.take()) {
        thread::spawn(move || stdin.write_all(&input));
    }
    let text = collect(child.stdout.take());
    let errors = collect(child.stderr.take());
    let status = wait(child, request, cancellation)?;
    let text = text.recv_timeout(DRAIN_LIMIT).unwrap_or_default();
    let errors = errors.recv_timeout(DRAIN_LIMIT).unwrap_or_default();
    Ok(Output { text, errors: tail(&errors), code: exit_code(status), duration: started.elapsed() })
}

fn command_for(request: &Request) -> io::Result<Command> {
    let mut command = Command::new(&request.program);
    command.args(&request.arguments).envs(request.environment.iter().cloned());
    command.stdin(if request.input.is_some() { Stdio::piped() } else { Stdio::null() });
    match &request.log_file {
        Some(path) => {
            let log = log_with_header(path)?;
            command.stdout(log.try_clone()?).stderr(log);
        }
        None => {
            command.stdout(Stdio::piped()).stderr(Stdio::piped());
        }
    }
    without_console(&mut command);
    Ok(command)
}

fn log_with_header(path: &PathBuf) -> io::Result<File> {
    let mut log = OpenOptions::new().create(true).append(true).open(path)?;
    writeln!(log, "--- {} ---", chrono::Utc::now().format("%Y-%m-%dT%H:%M:%SZ"))?;
    Ok(log)
}

fn collect(stream: Option<impl Read + Send + 'static>) -> Receiver<String> {
    let (sender, receiver) = mpsc::channel();
    if let Some(mut stream) = stream {
        thread::spawn(move || {
            let mut data = Vec::new();
            let _ = stream.by_ref().take(MOST_CAPTURED_BYTES).read_to_end(&mut data);
            let _ = io::copy(&mut stream, &mut io::sink());
            let _ = sender.send(String::from_utf8_lossy(&data).into_owned());
        });
    }
    receiver
}

fn wait(mut child: Child, request: &Request, cancellation: &Cancellation) -> Result<ExitStatus, Failure> {
    let pid = child.id();
    let (sender, finished) = mpsc::channel();
    cancellation.running().insert(pid, sender.clone());
    thread::spawn(move || sender.send(Finished::Exited(child.wait())));
    let outcome = if cancellation.is_cancelled() {
        Ok(Finished::Cancelled)
    } else {
        finished.recv_timeout(request.timeout)
    };
    cancellation.running().remove(&pid);
    let failure = match outcome {
        Ok(Finished::Exited(status)) if !cancellation.is_cancelled() => {
            return status.map_err(|error| Failure::CannotStart(error.to_string()));
        }
        Ok(_) => Failure::Cancelled,
        Err(RecvTimeoutError::Timeout | RecvTimeoutError::Disconnected) => Failure::TimedOut(request.timeout),
    };
    stop(pid, false);
    if !exits_within(&finished, request.kill_grace) {
        stop(pid, true);
        exits_within(&finished, request.kill_grace);
    }
    Err(failure)
}

fn exits_within(finished: &Receiver<Finished>, limit: Duration) -> bool {
    let deadline = Instant::now() + limit;
    loop {
        match finished.recv_timeout(deadline.saturating_duration_since(Instant::now())) {
            Ok(Finished::Exited(_)) | Err(RecvTimeoutError::Disconnected) => return true,
            Ok(Finished::Cancelled) => {}
            Err(RecvTimeoutError::Timeout) => return false,
        }
    }
}

fn tail(errors: &str) -> String {
    let trimmed = errors.trim();
    let start = trimmed.char_indices().rev().nth(LONGEST_ERRORS - 1).map_or(0, |(index, _)| index);
    trimmed[start..].to_owned()
}

#[cfg(unix)]
pub fn stop(pid: u32, force: bool) {
    use rustix::process::{Pid, Signal, kill_process};
    let signal = if force { Signal::KILL } else { Signal::TERM };
    if let Some(pid) = i32::try_from(pid).ok().and_then(Pid::from_raw) {
        let _ = kill_process(pid, signal);
    }
}

#[cfg(windows)]
pub fn stop(pid: u32, _force: bool) {
    let mut command = Command::new("taskkill");
    command.args(["/PID", &pid.to_string(), "/T", "/F"]).stdout(Stdio::null()).stderr(Stdio::null());
    without_console(&mut command);
    let _ = command.status();
}

#[cfg(unix)]
pub fn without_console(_command: &mut Command) {}

#[cfg(windows)]
pub fn without_console(command: &mut Command) {
    use std::os::windows::process::CommandExt;
    const CREATE_NO_WINDOW: u32 = 0x0800_0000;
    command.creation_flags(CREATE_NO_WINDOW);
}

#[cfg(unix)]
fn exit_code(status: ExitStatus) -> i32 {
    use std::os::unix::process::ExitStatusExt;
    status.code().unwrap_or_else(|| -status.signal().unwrap_or(1))
}

#[cfg(windows)]
fn exit_code(status: ExitStatus) -> i32 {
    status.code().unwrap_or(1)
}
