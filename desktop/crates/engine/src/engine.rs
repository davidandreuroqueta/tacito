use crate::agenda::Agenda;
use crate::background::Background;
use crate::checks;
use crate::deliveries::Announced;
use crate::desktop::{Desktop, Notification, Recorder, Screen, Secrets};
use crate::menu::{self, MenuAction, Tray};
use crate::notebook::Notebook;
use crate::question::Question;
use crate::recording::Active;
use crate::work::Workers;
use chrono::{DateTime, Local, TimeDelta};
use serde_json::{Value, json};
use std::collections::{BTreeMap, BTreeSet};
use std::path::PathBuf;
use std::sync::Arc;
use std::sync::mpsc::{Receiver, RecvTimeoutError, Sender};
use std::time::{Duration, Instant};
use tacito_audio::{MicrophoneUser, Notice};
use tacito_core::brief::{BriefRuns, Goal};
use tacito_core::commands::{self, Command, Lane};
use tacito_core::config::Config;
use tacito_core::detection::{DetectionMachine, Limits, Phase};
use tacito_core::flow::RecordingFlow;
use tacito_core::l10n::Phrase;
use tacito_core::pipeline::{self, Pipeline};
use tacito_core::platform::Folders;
use tacito_core::preferences::PreferencesFile;
use tacito_core::process::Cancellation;
use tacito_core::queue::ProcessingQueue;
use tacito_core::{log, text};

const TICK: Duration = Duration::from_secs(2);
const SLOW_TICK: Duration = Duration::from_secs(30);
const IDLE: Duration = Duration::from_secs(3600);
const PAUSE: TimeDelta = TimeDelta::hours(1);
const QUIT_LIMIT: Duration = Duration::from_secs(20);
const RECENT: i64 = 150;
pub const MAIN: &str = "main";
pub const NOTES: &str = "notes";
pub const PROMPT: &str = "prompt";
pub const NOTICE: &str = "notice";

pub type Continuation = Box<dyn FnOnce(&mut Engine) + Send>;

pub enum Message {
    Sound(Notice),
    Menu(MenuAction),
    NotesShortcut,
    Notified { id: String, action: String },
    Window(Value),
    WindowsGone,
    Region(Result<Vec<u8>, Phrase>),
    Reopen,
    Refresh,
    Done(Continuation),
    Quit,
}

pub struct Parts {
    pub desktop: Box<dyn Desktop>,
    pub recorder: Arc<dyn Recorder>,
    pub screen: Arc<dyn Screen>,
    pub secrets: Arc<dyn Secrets>,
    pub folders: Folders,
    pub results: Sender<Message>,
    pub version: String,
}

pub struct Engine {
    pub desktop: Box<dyn Desktop>,
    pub recorder: Arc<dyn Recorder>,
    pub screen: Arc<dyn Screen>,
    pub secrets: Arc<dyn Secrets>,
    pub folders: Folders,
    pub version: String,
    pub config: Config,
    pub config_problem: Option<Phrase>,
    pub preferences: PreferencesFile,
    pub machine: DetectionMachine,
    pub flow: RecordingFlow,
    pub active: Option<Active>,
    pub question: Question,
    pub notebook: Option<Notebook>,
    pub agenda: Agenda,
    pub background: Background,
    pub briefs: BriefRuns,
    pub edited_goals: Option<(PathBuf, Vec<Goal>)>,
    pub queue: ProcessingQueue,
    pub processing: Cancellation,
    pub recent: Value,
    pub microphones: Vec<MicrophoneUser>,
    pub sound_problem: Option<Phrase>,
    pub paused_until: Option<DateTime<Local>>,
    pub last_error: String,
    pub last_incident: String,
    pub windows: BTreeSet<String>,
    pub notice_targets: BTreeMap<String, String>,
    pub announced: Option<Announced>,
    pub setup: Option<Cancellation>,
    pub quitting: Option<Instant>,
    pub finished: bool,
    workers: Workers,
    shown_tray: Option<Tray>,
    shown_state: Value,
    ticked: Instant,
    next_notice: u64,
}

pub fn run(engine: &mut Engine, messages: &Receiver<Message>) {
    while !engine.finished {
        let wait = engine.next_wake().saturating_duration_since(Instant::now());
        match messages.recv_timeout(wait) {
            Ok(message) => engine.handle(message),
            Err(RecvTimeoutError::Timeout) => engine.wake(),
            Err(RecvTimeoutError::Disconnected) => return,
        }
    }
}

impl Engine {
    pub fn new(parts: Parts) -> Engine {
        let reading = Config::load(&parts.folders.config_file(), &Config::default());
        let config = reading.value;
        let preferences = PreferencesFile::open(&parts.folders.preferences_file());
        let agenda = Agenda::open(&parts.folders);
        Engine {
            machine: DetectionMachine::new(limits(&config)),
            desktop: parts.desktop,
            recorder: parts.recorder,
            screen: parts.screen,
            secrets: parts.secrets,
            folders: parts.folders,
            version: parts.version,
            config,
            config_problem: reading.problem,
            preferences,
            flow: RecordingFlow::default(),
            active: None,
            question: Question::default(),
            notebook: None,
            agenda,
            background: Background::default(),
            briefs: BriefRuns::default(),
            edited_goals: None,
            queue: ProcessingQueue::default(),
            processing: Cancellation::default(),
            recent: json!([]),
            microphones: Vec::new(),
            sound_problem: None,
            paused_until: None,
            last_error: String::new(),
            last_incident: String::new(),
            windows: BTreeSet::new(),
            notice_targets: BTreeMap::new(),
            announced: None,
            setup: None,
            quitting: None,
            finished: false,
            workers: Workers::new(parts.results),
            shown_tray: None,
            shown_state: Value::Null,
            ticked: Instant::now(),
            next_notice: 0,
        }
    }

    pub fn start(&mut self, show_window: bool) {
        let folder = self.config.meetings_folder(&self.folders);
        log!("Tacito {} started · meetings={}", self.version, folder.display());
        if let Err(error) = tacito_core::files::create_private_folder(&folder) {
            log!("meetings: the folder cannot be created: {error}");
        }
        if let Some(problem) = self.pipeline_problem() {
            log!("ERROR: {}", problem.english);
        }
        let first_time = !self.preferences.get().shown_before;
        if show_window || first_time {
            self.show_main();
        }
        self.refresh_calendars();
        self.retry_pending();
        self.refresh_recent();
        self.publish();
    }

    pub fn handle(&mut self, message: Message) {
        match message {
            Message::Sound(notice) => self.hear(notice),
            Message::Menu(action) => self.choose(action),
            Message::NotesShortcut => self.toggle_notes(),
            Message::Notified { id, action } => self.notified(&id, &action),
            Message::Window(request) => self.window_says(&request),
            Message::WindowsGone => self.windows_gone(),
            Message::Region(image) => self.region_captured(image),
            Message::Reopen => self.show_main(),
            Message::Refresh => self.refresh_calendars(),
            Message::Done(continuation) => continuation(self),
            Message::Quit => self.quit(),
        }
        self.review_quit(Instant::now());
        self.publish();
    }

    pub fn wake(&mut self) {
        let now = Instant::now();
        if now >= self.ticked + self.tick_interval() {
            self.tick(Local::now());
        }
        self.save_due_notes(now);
        self.review_agenda();
        self.review_quit(now);
        self.publish();
    }

    pub fn next_wake(&self) -> Instant {
        let notes = self.notebook.as_ref().and_then(|notebook| notebook.save_at);
        let quit = self.quitting;
        let calendar = self.agenda.next_review().filter(|_| self.config.use_calendar);
        [Some(self.ticked + self.tick_interval()), notes, quit, calendar]
            .into_iter()
            .flatten()
            .min()
            .unwrap_or(self.ticked + IDLE)
    }

    fn tick_interval(&self) -> Duration {
        let holds_microphone =
            self.machine.app.as_ref().is_some_and(|app| self.apps_with_microphone().contains(app));
        match self.machine.phase {
            Phase::Recording | Phase::Candidate => TICK,
            Phase::Asking | Phase::Ignored if !holds_microphone => TICK,
            _ if self.active.is_some() => TICK,
            _ if self.paused_until.is_some() || !self.microphones.is_empty() => SLOW_TICK,
            _ => IDLE,
        }
    }

    pub fn tick(&mut self, now: DateTime<Local>) {
        self.ticked = Instant::now();
        if self.paused_until.is_some_and(|until| until <= now) {
            self.paused_until = None;
        }
        self.detect(now);
        self.run_background();
    }

    fn hear(&mut self, notice: Notice) {
        match notice {
            Notice::MicrophoneUsers(users) => {
                self.microphones = users;
                self.tick(Local::now());
            }
            Notice::Incident(incident) => self.incident(&incident),
            Notice::ClipEnded => self.tell("clip", json!({"key": null})),
            Notice::Unavailable(problem) => {
                log!("sound: {}", problem.english);
                self.sound_problem = Some(problem);
            }
            Notice::Available => self.sound_problem = None,
        }
    }

    pub fn work<T: Send + 'static>(
        &mut self,
        lane: Lane,
        work: impl FnOnce() -> T + Send + 'static,
        then: impl FnOnce(&mut Engine, T) + Send + 'static,
    ) {
        self.workers.start(lane, work, then);
    }

    pub fn pipeline(&self) -> Option<Pipeline> {
        let python = self.config.interpreter(&self.folders)?;
        Some(Pipeline::new(python, &self.folders))
    }

    pub fn pipeline_problem(&self) -> Option<Phrase> {
        self.config.pipeline_problem(&self.folders)
    }

    pub fn ask_pipeline(
        &mut self,
        command: Command,
        cancellation: Cancellation,
        then: impl FnOnce(&mut Engine, Result<Value, Phrase>) + Send + 'static,
    ) {
        let problem = self.pipeline_problem();
        let (Some(pipeline), None) = (self.pipeline(), &problem) else {
            then(self, Err(problem.unwrap_or_else(|| Phrase::verbatim(""))));
            return;
        };
        let mut request = pipeline.request(&command.arguments, command.limit);
        request.input = command.input.clone().map(String::into_bytes);
        let lane = command.lane;
        let work =
            move || pipeline::run(&command.name, &request, &cancellation, |output| command.interpret(output));
        self.work(lane, work, then);
    }

    pub fn reload_config(&mut self) {
        let reading = Config::load(&self.folders.config_file(), &self.config);
        self.config = reading.value;
        self.config_problem = reading.problem;
        self.machine.limits = limits(&self.config);
    }

    pub fn refresh_recent(&mut self) {
        let Some(command) = commands::command("meetings.list", &json!({"count": RECENT})) else { return };
        self.ask_pipeline(command, Cancellation::default(), |engine, listed| match listed {
            Ok(meetings) => {
                engine.recent = meetings;
                let meetings = engine.recent.clone();
                engine.tell("recent", meetings);
            }
            Err(problem) if engine.pipeline_problem().is_none() => {
                engine.last_error = text!("I could not read the meetings: %@", problem.text);
            }
            Err(_) => {}
        });
    }

    pub fn fail(&mut self, problem: &Phrase) {
        log!("ERROR: {}", problem.english);
        self.last_error.clone_from(&problem.text);
        self.notify("Tácito", &problem.text, None);
    }

    pub fn notify(&mut self, title: &str, body: &str, opens: Option<&str>) {
        self.next_notice += 1;
        let id = format!("notice-{}", self.next_notice);
        let mut actions = Vec::new();
        if let Some(target) = opens {
            actions.push(("open".to_owned(), text!("Open")));
            self.notice_targets.insert(id.clone(), target.to_owned());
            while self.notice_targets.len() > 20 {
                self.notice_targets.pop_first();
            }
        }
        if checks::notifications_work(&self.desktop.facts()) {
            let (title, body) = (title.to_owned(), body.to_owned());
            self.desktop.notify(&Notification { id, title, body, actions, urgent: false });
        } else {
            let opens = opens.is_some();
            let notice = json!({"kind": "notice", "id": id, "title": title, "body": body, "opens": opens});
            self.show_notice(notice);
        }
    }

    pub fn notified(&mut self, id: &str, action: &str) {
        if id == crate::question::NOTIFICATION {
            self.question_notification(action);
            return;
        }
        if self.deliver_finished(id, action) {
            return;
        }
        if let Some(target) = self.notice_targets.remove(id) {
            self.open_meeting(&target);
        }
    }

    pub fn tell(&mut self, event: &str, data: Value) {
        if !self.windows.is_empty() {
            self.desktop.send(json!({"event": event, "data": data}));
        }
    }

    pub fn show_main(&mut self) {
        self.reload_config();
        self.preferences.change(|preferences| preferences.shown_before = true);
        self.show(MAIN, json!({}));
        self.refresh_stale_calendars();
    }

    pub fn show(&mut self, window: &str, arguments: Value) {
        self.windows.insert(window.to_owned());
        let preferences = self.preferences.get();
        self.desktop.show_window(window, arguments, preferences.windows.get(window));
    }

    pub fn open_meeting(&mut self, folder: &str) {
        self.show(MAIN, json!({"meeting": folder}));
    }

    pub fn windows_gone(&mut self) {
        self.desktop.windows_gone();
        self.windows.clear();
        self.shown_state = Value::Null;
        self.recorder.stop_playback();
        self.hide_notebook();
        self.notice_closed();
    }

    pub fn publish(&mut self) {
        let tray = menu::build(self);
        if self.shown_tray.as_ref() != Some(&tray) {
            self.desktop.show_tray(&tray);
            self.shown_tray = Some(tray);
        }
        if self.windows.is_empty() {
            return;
        }
        let state = self.state();
        if state != self.shown_state {
            self.shown_state = state.clone();
            self.tell("state", state);
        }
    }

    fn choose(&mut self, action: MenuAction) {
        match action {
            MenuAction::OpenMain => self.show_main(),
            MenuAction::Stop => self.stop_by_hand(false),
            MenuAction::Discard => self.stop_by_hand(true),
            MenuAction::Record { with_screen } => self.record_now(with_screen, "menu"),
            MenuAction::Ignore => self.ignore(),
            MenuAction::ChooseEvent(index) => self.choose_event(index),
            MenuAction::ChangeEvent(index) => self.change_event(index),
            MenuAction::Notes => self.show_notes(),
            MenuAction::NewNote => self.new_note(),
            MenuAction::Search => self.show(MAIN, json!({"search": true})),
            MenuAction::Meeting(folder) => self.open_meeting(&folder),
            MenuAction::MeetingsFolder => {
                let folder = self.config.meetings_folder(&self.folders);
                self.open_outside(&folder.display().to_string());
            }
            MenuAction::TranscribePending => self.retry_pending(),
            MenuAction::Pause => self.toggle_pause(),
            MenuAction::LoginItem => self.toggle_login_item(),
            MenuAction::Permissions => self.show(MAIN, json!({"section": "settings", "page": "permissions"})),
            MenuAction::Configuration => self.edit_configuration(),
            MenuAction::Log => {
                let file = self.folders.log_file();
                self.open_outside(&file.display().to_string());
            }
            MenuAction::Quit => self.quit(),
        }
    }

    pub fn open_outside(&mut self, target: &str) {
        if let Err(problem) = self.desktop.open(target) {
            self.fail(&problem);
        }
    }

    pub fn toggle_pause(&mut self) {
        self.paused_until = if self.paused_until.is_none() { Some(Local::now() + PAUSE) } else { None };
        self.ticked = Instant::now();
    }

    pub fn toggle_login_item(&mut self) {
        let enabled = self.desktop.facts().login_item.unwrap_or(false);
        if let Err(problem) = self.desktop.set_login_item(!enabled) {
            self.fail(&tacito_core::phrase!("Login: %@", &problem));
        }
    }

    fn edit_configuration(&mut self) {
        let path = self.folders.config_file();
        if !path.exists() {
            let config = serde_json::to_vec_pretty(&Config::default()).unwrap_or_default();
            let parent = path.parent().map_or(Ok(()), tacito_core::files::create_private_folder);
            if let Err(error) = parent.and_then(|()| tacito_core::files::write_atomic(&path, &config)) {
                log!("config: it could not be created: {error}");
            }
        }
        self.open_outside(&path.display().to_string());
    }

    pub fn quit(&mut self) {
        if self.quitting.is_some() {
            return;
        }
        log!("quit: requested");
        self.close_notebook();
        self.background.cancel();
        self.flow.terminate();
        self.quitting = Some(Instant::now() + QUIT_LIMIT);
        self.close_for_quit();
    }

    pub fn review_quit(&mut self, now: Instant) {
        let Some(deadline) = self.quitting.filter(|_| !self.finished) else { return };
        let late = now >= deadline;
        let closing = self.flow.busy(self.active.is_some());
        if closing && !late {
            return;
        }
        if closing {
            log!("quit: the recording did not close in time");
        }
        self.processing.cancel();
        if let Some(setup) = &self.setup {
            setup.cancel();
        }
        let working = self.queue.current().is_some() || self.setup.is_some();
        if working && !late {
            return;
        }
        if working {
            log!("quit: the pipeline did not stop in time");
        }
        self.desktop.close_windows();
        self.finished = true;
    }
}

fn limits(config: &Config) -> Limits {
    Limits {
        detect_after_s: config.detect_after_s,
        end_after_s: config.end_after_s,
        max_hours: config.max_hours,
    }
}
