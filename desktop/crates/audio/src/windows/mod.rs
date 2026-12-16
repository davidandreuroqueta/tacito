mod capture;
mod devices;
mod playback;
mod streams;
mod users;

use crate::{CaptureRequest, Captured, Clip, Levels, Notice};
use capture::Capture;
use playback::Playing;
use std::sync::mpsc::{self, Receiver, RecvTimeoutError, Sender};
use std::sync::{Arc, Mutex, PoisonError};
use std::thread;
use std::time::{Duration, Instant};
use tacito_core::l10n::Phrase;
use tacito_core::{log, phrase};

const ANSWER_LIMIT: Duration = Duration::from_secs(10);
const CHECK_EVERY: Duration = Duration::from_secs(1);

pub type Notify = Arc<dyn Fn(Notice) + Send + Sync>;

enum Command {
    Start(CaptureRequest, Sender<Result<(), Phrase>>),
    Stop(Sender<Captured>),
    Play(Clip),
    StopPlayback,
    ClipEnded(u64),
}

pub struct Sound {
    commands: Sender<Command>,
    levels: Arc<Levels>,
}

struct Session {
    commands: Sender<Command>,
    notify: Notify,
    levels: Arc<Levels>,
    capture: Option<Capture>,
    playing: Option<Playing>,
    clips: u64,
}

impl Sound {
    pub fn open(notify: impl Fn(Notice) + Send + 'static) -> Sound {
        let (commands, receiver) = mpsc::channel();
        let levels = Arc::new(Levels::default());
        let notify = Mutex::new(notify);
        let notify: Notify =
            Arc::new(move |notice| (notify.lock().unwrap_or_else(PoisonError::into_inner))(notice));
        let session = Session {
            commands: commands.clone(),
            notify: Arc::clone(&notify),
            levels: Arc::clone(&levels),
            capture: None,
            playing: None,
            clips: 0,
        };
        let session = thread::Builder::new().name("sound".into()).spawn(move || session.run(&receiver));
        let users = thread::Builder::new().name("microphones".into()).spawn(move || users::watch(&notify));
        for error in [session, users].into_iter().filter_map(Result::err) {
            log!("sound: the thread does not start: {error}");
        }
        Sound { commands, levels }
    }

    pub fn start(&self, request: CaptureRequest) -> Result<(), Phrase> {
        let (sender, answer) = mpsc::channel();
        let silent = || phrase!("The audio of Windows does not answer");
        self.commands.send(Command::Start(request, sender)).map_err(|_| silent())?;
        answer.recv_timeout(ANSWER_LIMIT).unwrap_or_else(|_| Err(silent()))
    }

    pub fn stop(&self) -> Captured {
        let (sender, answer) = mpsc::channel();
        if self.commands.send(Command::Stop(sender)).is_err() {
            return Captured::default();
        }
        answer.recv_timeout(ANSWER_LIMIT).unwrap_or_default()
    }

    pub fn levels(&self) -> (f32, f32) {
        self.levels.read()
    }

    pub fn play(&self, clip: Clip) {
        let _ = self.commands.send(Command::Play(clip));
    }

    pub fn stop_playback(&self) {
        let _ = self.commands.send(Command::StopPlayback);
    }
}

impl Session {
    fn run(mut self, commands: &Receiver<Command>) {
        let prepared = wasapi::initialize_mta();
        if prepared.is_err() {
            log!("sound: COM does not start: {}", prepared.message());
        }
        (self.notify)(Notice::Available);
        let mut checked = Instant::now();
        loop {
            let command = if self.capture.is_some() {
                commands.recv_timeout(CHECK_EVERY.saturating_sub(checked.elapsed()))
            } else {
                commands.recv().map_err(|_| RecvTimeoutError::Disconnected)
            };
            match command {
                Ok(command) => self.obey(command),
                Err(RecvTimeoutError::Timeout) => {}
                Err(RecvTimeoutError::Disconnected) => return,
            }
            if checked.elapsed() >= CHECK_EVERY {
                checked = Instant::now();
                if let Some(capture) = &mut self.capture {
                    capture.check(&self.notify);
                }
            }
        }
    }

    fn obey(&mut self, command: Command) {
        match command {
            Command::Start(request, answer) => drop(answer.send(self.start(request))),
            Command::Stop(answer) => {
                let captured = self.capture.take().map_or_else(Captured::default, Capture::finish);
                drop(answer.send(captured));
            }
            Command::Play(clip) => {
                self.clips += 1;
                let (commands, turn) = (self.commands.clone(), self.clips);
                let ended = move || drop(commands.send(Command::ClipEnded(turn)));
                self.playing = Some(Playing::open(clip, ended));
            }
            Command::StopPlayback => self.playing = None,
            Command::ClipEnded(turn) => {
                if turn == self.clips && self.playing.take().is_some() {
                    (self.notify)(Notice::ClipEnded);
                }
            }
        }
    }

    fn start(&mut self, request: CaptureRequest) -> Result<(), Phrase> {
        if self.capture.is_some() {
            return Err(phrase!("a recording is already in progress"));
        }
        self.capture = Some(Capture::open(request, &self.levels)?);
        Ok(())
    }
}
