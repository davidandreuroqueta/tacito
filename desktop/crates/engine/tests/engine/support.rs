use serde_json::{Value, json};
use std::cell::RefCell;
use std::collections::{BTreeMap, BTreeSet};
use std::fs;
use std::path::{Path, PathBuf};
use std::rc::Rc;
use std::sync::mpsc::{self, Receiver, Sender};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};
use tacito_audio::{CaptureRequest, Captured, Clip, MicrophoneUser, Notice};
use tacito_core::config::MeetingApp;
use tacito_core::l10n::{Language, Phrase, set_language};
use tacito_core::platform::Folders;
use tacito_engine::{
    Desktop, Engine, Entry, Facts, MenuAction, Message, Notification, Parts, Reach, Recorder, Screen,
    Secrets, Tray, WindowSight,
};

const PATIENCE: Duration = Duration::from_secs(20);

#[derive(Default)]
pub struct Seen {
    pub tray: Option<Tray>,
    pub notifications: Vec<Notification>,
    pub withdrawn: Vec<String>,
    pub windows: Vec<(String, Value)>,
    pub hidden: Vec<String>,
    pub messages: Vec<Value>,
    pub opened: Vec<String>,
    pub login_item: bool,
    pub running: BTreeSet<String>,
    pub notifications_missing: bool,
    pub screen_missing: bool,
    pub closed: bool,
}

pub struct FakeDesktop(Rc<RefCell<Seen>>);

impl Desktop for FakeDesktop {
    fn show_tray(&mut self, tray: &Tray) {
        self.0.borrow_mut().tray = Some(tray.clone());
    }

    fn notify(&mut self, notification: &Notification) {
        self.0.borrow_mut().notifications.push(notification.clone());
    }

    fn withdraw(&mut self, id: &str) {
        self.0.borrow_mut().withdrawn.push(id.to_owned());
    }

    fn show_window(&mut self, name: &str, arguments: Value, _place: Option<&Value>) {
        self.0.borrow_mut().windows.push((name.to_owned(), arguments));
    }

    fn hide_window(&mut self, name: &str) {
        self.0.borrow_mut().hidden.push(name.to_owned());
    }

    fn window_closed(&mut self, _name: &str, turn: u64) -> bool {
        turn > 0
    }

    fn windows_gone(&mut self) {}

    fn send(&mut self, message: Value) {
        self.0.borrow_mut().messages.push(message);
    }

    fn close_windows(&mut self) {
        self.0.borrow_mut().closed = true;
    }

    fn open(&mut self, target: &str) -> Result<(), Phrase> {
        self.0.borrow_mut().opened.push(target.to_owned());
        Ok(())
    }

    fn reveal(&mut self, path: &Path) {
        self.0.borrow_mut().opened.push(path.display().to_string());
    }

    fn set_login_item(&mut self, enabled: bool) -> Result<(), Phrase> {
        self.0.borrow_mut().login_item = enabled;
        Ok(())
    }

    fn capture_region(&mut self) -> Result<(), Phrase> {
        Err(Phrase::verbatim("no portal"))
    }

    fn running_programs(&self) -> BTreeSet<String> {
        self.0.borrow().running.clone()
    }

    fn meeting_window(&self) -> WindowSight {
        WindowSight::Nothing
    }

    fn free_memory(&self) -> Option<u64> {
        Some(80)
    }

    fn facts(&self) -> Facts {
        let seen = self.0.borrow();
        let reach = |missing: bool| {
            if missing { Reach::Missing(Phrase::verbatim("missing")) } else { Reach::Works }
        };
        Facts {
            notifications: reach(seen.notifications_missing),
            shortcut: Reach::Works,
            shortcut_label: "Ctrl+Alt+N".into(),
            screen: reach(seen.screen_missing),
            tray: Reach::Works,
            login_item: Some(seen.login_item),
        }
    }
}

#[derive(Default)]
pub struct FakeRecorder {
    pub seconds: Mutex<f64>,
    pub refuses: Mutex<bool>,
    pub requests: Mutex<Vec<CaptureRequest>>,
    pub clips: Mutex<usize>,
}

impl Recorder for FakeRecorder {
    fn start(&self, request: CaptureRequest) -> Result<(), Phrase> {
        if *self.refuses.lock().unwrap() {
            return Err(Phrase::verbatim("no sound server"));
        }
        fs::write(&request.me, "me").unwrap();
        fs::write(&request.others, "others").unwrap();
        self.requests.lock().unwrap().push(request);
        Ok(())
    }

    fn stop(&self) -> Captured {
        let seconds = *self.seconds.lock().unwrap();
        Captured {
            seconds: vec![seconds, seconds],
            microphones: vec!["Headset".into()],
            ..Captured::default()
        }
    }

    fn levels(&self) -> (f32, f32) {
        (0.5, 0.0)
    }

    fn play(&self, _clip: Clip) {
        *self.clips.lock().unwrap() += 1;
    }

    fn stop_playback(&self) {}
}

pub struct FakeScreen;

impl Screen for FakeScreen {
    fn start(&self, _file: &Path, _app: Option<&MeetingApp>) -> Result<(), Phrase> {
        Err(Phrase::verbatim("no screen"))
    }

    fn stop(&self) -> Option<Value> {
        None
    }
}

#[derive(Default)]
pub struct FakeSecrets(pub Mutex<BTreeMap<String, String>>);

impl Secrets for FakeSecrets {
    fn read(&self, account: &str) -> Result<Option<String>, Phrase> {
        Ok(self.0.lock().unwrap().get(account).cloned())
    }

    fn write(&self, account: &str, secret: Option<&str>) -> Result<(), Phrase> {
        let mut secrets = self.0.lock().unwrap();
        match secret {
            Some(secret) => drop(secrets.insert(account.to_owned(), secret.to_owned())),
            None => drop(secrets.remove(account)),
        }
        Ok(())
    }
}

pub struct World {
    pub engine: Engine,
    pub seen: Rc<RefCell<Seen>>,
    pub recorder: Arc<FakeRecorder>,
    pub secrets: Arc<FakeSecrets>,
    pub home: tempfile::TempDir,
    messages: Receiver<Message>,
    _sender: Sender<Message>,
}

impl World {
    pub fn new(config: Value) -> World {
        World::with_pipeline(config, None)
    }

    pub fn with_pipeline(mut config: Value, script: Option<&str>) -> World {
        set_language(Language::English);
        let home = tempfile::tempdir().unwrap();
        let folders = folders(home.path());
        config["meetings_dir"] = json!(home.path().join("meetings"));
        if let Some(script) = script {
            config["python"] = json!(program(home.path(), script));
        }
        fs::create_dir_all(&folders.config).unwrap();
        fs::write(folders.config.join("config.json"), config.to_string()).unwrap();
        World::open(home)
    }

    pub fn restart(self) -> World {
        World::open(self.home)
    }

    fn open(home: tempfile::TempDir) -> World {
        let folders = folders(home.path());
        let seen = Rc::new(RefCell::new(Seen::default()));
        let recorder = Arc::new(FakeRecorder { seconds: Mutex::new(120.0), ..FakeRecorder::default() });
        let secrets = Arc::new(FakeSecrets::default());
        let (sender, messages) = mpsc::channel();
        let engine = Engine::new(Parts {
            desktop: Box::new(FakeDesktop(Rc::clone(&seen))),
            recorder: Arc::clone(&recorder) as Arc<dyn Recorder>,
            screen: Arc::new(FakeScreen),
            secrets: Arc::clone(&secrets) as Arc<dyn Secrets>,
            folders,
            results: sender.clone(),
            version: "1.2.3".into(),
        });
        World { engine, seen, recorder, secrets, home, messages, _sender: sender }
    }

    pub fn until(&mut self, what: &str, reached: impl Fn(&World) -> bool) {
        let deadline = Instant::now() + PATIENCE;
        while !reached(self) {
            let left = deadline.saturating_duration_since(Instant::now());
            assert!(!left.is_zero(), "never happened: {what}");
            if let Ok(message) = self.messages.recv_timeout(left.min(Duration::from_millis(50))) {
                self.engine.handle(message);
            }
        }
    }

    pub fn microphone(&mut self, programs: &[&str]) {
        let users = programs
            .iter()
            .map(|program| MicrophoneUser { programs: vec![(*program).to_owned()], process: None })
            .collect();
        self.engine.handle(Message::Sound(Notice::MicrophoneUsers(users)));
    }

    pub fn menu(&mut self, action: MenuAction) {
        self.engine.handle(Message::Menu(action));
    }

    pub fn call(&mut self, method: &str, params: Value) -> Value {
        let id = json!(method);
        self.seen.borrow_mut().messages.clear();
        self.engine.handle(Message::Window(json!({"id": id, "method": method, "params": params})));
        let answer = |world: &World| {
            world.seen.borrow().messages.iter().find(|message| message.get("id") == Some(&id)).cloned()
        };
        self.until(method, |world| answer(world).is_some());
        answer(self).unwrap()
    }

    pub fn meetings(&self) -> Vec<PathBuf> {
        let mut found: Vec<PathBuf> = fs::read_dir(self.home.path().join("meetings"))
            .map(|entries| entries.filter_map(|entry| Some(entry.ok()?.path())).collect())
            .unwrap_or_default();
        found.sort();
        found
    }

    pub fn meta(&self, folder: &Path) -> Value {
        serde_json::from_slice(&fs::read(folder.join("meta.json")).unwrap()).unwrap()
    }

    pub fn notice(&self) -> Option<Value> {
        let seen = self.seen.borrow();
        seen.windows.iter().rfind(|(name, _)| name == "notice").map(|(_, arguments)| arguments.clone())
    }

    pub fn capturing(&mut self) {
        self.until("capturing", |world| world.engine.active.as_ref().is_some_and(|active| active.capturing));
    }

    pub fn labels(&self) -> Vec<String> {
        let seen = self.seen.borrow();
        let entries = &seen.tray.as_ref().unwrap().entries;
        entries
            .iter()
            .filter_map(|entry| match entry {
                Entry::Separator => None,
                Entry::Info(label) | Entry::Action { label, .. } | Entry::Submenu { label, .. } => {
                    Some(label.clone())
                }
            })
            .collect()
    }

    pub fn events(&self, name: &str) -> Vec<Value> {
        let seen = self.seen.borrow();
        seen.messages
            .iter()
            .filter(|message| message.get("event") == Some(&json!(name)))
            .map(|message| message["data"].clone())
            .collect()
    }
}

fn folders(home: &Path) -> Folders {
    Folders { config: home.join("config"), data: home.join("data"), home: home.to_path_buf() }
}

#[cfg(unix)]
fn program(home: &Path, script: &str) -> PathBuf {
    use std::os::unix::fs::PermissionsExt;
    let path = home.join("python");
    fs::write(&path, format!("#!/bin/sh\nshift 3\n{script}\n")).unwrap();
    fs::set_permissions(&path, fs::Permissions::from_mode(0o755)).unwrap();
    path
}

#[cfg(windows)]
fn program(home: &Path, _script: &str) -> PathBuf {
    home.join("python.exe")
}
