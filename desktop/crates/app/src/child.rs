use serde_json::{Value, json};
use std::collections::BTreeMap;
use std::io::{BufRead, BufReader, Write};
use std::path::PathBuf;
use std::process::{Child, ChildStdin, ChildStdout, Command, Stdio};
use std::sync::Arc;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::mpsc::Sender;
use std::thread;
use std::time::{Duration, Instant};
use tacito_core::log;
use tacito_core::process::without_console;
use tacito_engine::Message;

const PLAIN_DRAWING: (&str, &str) = ("WEBKIT_DISABLE_COMPOSITING_MODE", "1");
const CLOSE_LIMIT: Duration = Duration::from_secs(3);

struct Running {
    process: Child,
    input: ChildStdin,
}

pub struct Windows {
    program: PathBuf,
    engine: Sender<Message>,
    running: Option<Running>,
    shown: BTreeMap<String, u64>,
    turn: u64,
    generation: Arc<AtomicU64>,
}

impl Windows {
    pub fn new(program: PathBuf, engine: Sender<Message>) -> Windows {
        Windows {
            program,
            engine,
            running: None,
            shown: BTreeMap::new(),
            turn: 0,
            generation: Arc::new(AtomicU64::new(0)),
        }
    }

    pub fn show(&mut self, name: &str, arguments: &Value, place: Option<&Value>) {
        if self.running.is_none() {
            self.launch();
        }
        self.turn += 1;
        self.shown.insert(name.to_owned(), self.turn);
        let shown = json!({"show": name, "arguments": arguments, "turn": self.turn, "place": place});
        self.send(&json!({"window": shown}));
    }

    pub fn hide(&mut self, name: &str) {
        if self.shown.contains_key(name) {
            self.send(&json!({"window": {"hide": name}}));
        }
    }

    pub fn closed(&mut self, name: &str, turn: u64) -> bool {
        if self.shown.get(name).is_some_and(|latest| *latest > turn) {
            return false;
        }
        self.shown.remove(name);
        if self.shown.is_empty() {
            self.close();
        }
        true
    }

    pub fn send(&mut self, message: &Value) {
        let Some(running) = &mut self.running else { return };
        let mut line = message.to_string();
        line.push('\n');
        if let Err(error) = running.input.write_all(line.as_bytes()).and_then(|()| running.input.flush()) {
            log!("windows: the window process does not listen: {error}");
        }
    }

    pub fn close(&mut self) {
        self.shown.clear();
        self.generation.fetch_add(1, Ordering::AcqRel);
        if let Some(running) = self.running.take() {
            thread::spawn(move || reap(running));
        }
    }

    pub fn close_and_wait(&mut self) {
        self.generation.fetch_add(1, Ordering::AcqRel);
        if let Some(running) = self.running.take() {
            reap(running);
        }
    }

    fn launch(&mut self) {
        let mut command = Command::new(&self.program);
        command.env(PLAIN_DRAWING.0, PLAIN_DRAWING.1);
        command.stdin(Stdio::piped()).stdout(Stdio::piped()).stderr(Stdio::inherit());
        without_console(&mut command);
        let started = command.spawn().and_then(|mut process| {
            let ends = process.stdin.take().zip(process.stdout.take());
            ends.map(|(input, output)| (process, input, output)).ok_or_else(std::io::Error::last_os_error)
        });
        match started {
            Ok((process, input, output)) => {
                let generation = self.generation.fetch_add(1, Ordering::AcqRel) + 1;
                self.listen(output, generation);
                self.running = Some(Running { process, input });
            }
            Err(error) => {
                log!("windows: {} does not start: {error}", self.program.display());
                let _ = self.engine.send(Message::WindowsGone);
            }
        }
    }

    fn listen(&self, output: ChildStdout, generation: u64) {
        let (engine, current) = (self.engine.clone(), Arc::clone(&self.generation));
        thread::spawn(move || {
            for line in BufReader::new(output).lines().map_while(Result::ok) {
                match serde_json::from_str(&line) {
                    Ok(request) => {
                        let _ = engine.send(Message::Window(request));
                    }
                    Err(error) => log!("windows: a message is not valid: {error}"),
                }
            }
            if current.load(Ordering::Acquire) == generation {
                let _ = engine.send(Message::WindowsGone);
            }
        });
    }
}

fn reap(running: Running) {
    let Running { mut process, input } = running;
    drop(input);
    let deadline = Instant::now() + CLOSE_LIMIT;
    while Instant::now() < deadline {
        if !matches!(process.try_wait(), Ok(None)) {
            return;
        }
        thread::sleep(Duration::from_millis(20));
    }
    let _ = process.kill();
    let _ = process.wait();
}

#[cfg(all(test, unix))]
mod tests {
    use super::Windows;
    use serde_json::{Value, json};
    use std::fs;
    use std::os::unix::fs::PermissionsExt;
    use std::path::{Path, PathBuf};
    use std::sync::mpsc::{self, Receiver};
    use std::time::Duration;
    use tacito_engine::Message;

    const PATIENCE: Duration = Duration::from_secs(10);

    fn program(folder: &Path, script: &str) -> PathBuf {
        let path = folder.join("window");
        fs::write(&path, format!("#!/bin/sh\n{script}\n")).unwrap();
        fs::set_permissions(&path, fs::Permissions::from_mode(0o755)).unwrap();
        path
    }

    fn windows(program: PathBuf) -> (Windows, Receiver<Message>) {
        let (engine, messages) = mpsc::channel();
        (Windows::new(program, engine), messages)
    }

    fn request(messages: &Receiver<Message>) -> Value {
        match messages.recv_timeout(PATIENCE).unwrap() {
            Message::Window(request) => request,
            _ => panic!("another message"),
        }
    }

    #[test]
    fn one_process_shows_every_window_and_ends_with_the_last() {
        let folder = tempfile::tempdir().unwrap();
        let echo = program(folder.path(), &format!("cat\necho over > {}/over", folder.path().display()));
        let (mut windows, messages) = windows(echo);
        windows.send(&json!({"lost": true}));
        windows.show("main", &json!({"section": "home"}), None);
        windows.show("notes", &Value::Null, Some(&json!({"x": 1})));
        let shown = request(&messages);
        assert_eq!((&shown["window"]["show"], &shown["window"]["turn"]), (&json!("main"), &json!(1)));
        assert_eq!(request(&messages)["window"]["place"]["x"], 1);
        windows.hide("settings");
        windows.hide("notes");
        assert_eq!(request(&messages), json!({"window": {"hide": "notes"}}));
        windows.show("notes", &Value::Null, None);
        assert!(!windows.closed("notes", 2));
        assert!(windows.closed("notes", 3) && windows.running.is_some());
        assert!(windows.closed("main", 1) && windows.running.is_none());
        while !folder.path().join("over").exists() {
            std::thread::sleep(Duration::from_millis(10));
        }
        assert_eq!(request(&messages)["window"]["turn"], 3);
        assert!(messages.recv_timeout(Duration::from_millis(100)).is_err());
    }

    #[test]
    fn a_process_that_dies_or_does_not_start_is_reported() {
        let folder = tempfile::tempdir().unwrap();
        for program in [program(folder.path(), "echo nonsense"), folder.path().join("missing")] {
            let (mut windows, messages) = windows(program);
            windows.show("main", &Value::Null, None);
            assert!(matches!(messages.recv_timeout(PATIENCE), Ok(Message::WindowsGone)));
            windows.close_and_wait();
        }
    }
}
