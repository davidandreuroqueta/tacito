mod capture;
mod graph;
mod playback;
mod session;
mod streams;

use crate::{CaptureRequest, Captured, Clip, Levels, Notice};
use pipewire::channel::{self, Sender};
use std::sync::{Arc, mpsc};
use std::thread;
use std::time::Duration;
use tacito_core::l10n::Phrase;
use tacito_core::phrase;

const ANSWER_LIMIT: Duration = Duration::from_secs(10);

pub type Notify = Box<dyn Fn(Notice) + Send>;

pub enum Command {
    Start(CaptureRequest, mpsc::Sender<Result<(), Phrase>>),
    Stop(mpsc::Sender<Captured>),
    Play(Clip),
    StopPlayback,
}

pub struct Sound {
    commands: Sender<Command>,
    levels: Arc<Levels>,
}

impl Sound {
    pub fn open(notify: impl Fn(Notice) + Send + 'static) -> Sound {
        let (commands, receiver) = channel::channel();
        let levels = Arc::new(Levels::default());
        let shared = Arc::clone(&levels);
        let body = move || session::run(receiver, Box::new(notify), shared);
        if let Err(error) = thread::Builder::new().name("sound".into()).spawn(body) {
            tacito_core::log!("sound: the thread does not start: {error}");
        }
        Sound { commands, levels }
    }

    pub fn start(&self, request: CaptureRequest) -> Result<(), Phrase> {
        let (sender, answer) = mpsc::channel();
        let silent = || phrase!("PipeWire does not answer");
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
