#![cfg_attr(windows, windows_subsystem = "windows")]

mod child;
mod desk;
mod filming;
mod icon;
mod order;
mod region;
mod titles;

#[cfg(target_os = "linux")]
#[path = "linux/mod.rs"]
mod system;
#[cfg(windows)]
#[path = "windows/mod.rs"]
mod system;

use desk::Desk;
use order::Order;
use std::env;
use std::process::ExitCode;
use std::sync::Arc;
use std::sync::mpsc;
use tacito_audio::Sound;
use tacito_core::l10n::Phrase;
use tacito_core::log;
use tacito_core::platform::Folders;
use tacito_engine::{Engine, Message, Parts, Recorder};

const VERSION: &str = env!("CARGO_PKG_VERSION");

struct Listener(Sound);

impl Recorder for Listener {
    fn start(&self, request: tacito_audio::CaptureRequest) -> Result<(), Phrase> {
        self.0.start(request)
    }

    fn stop(&self) -> tacito_audio::Captured {
        self.0.stop()
    }

    fn levels(&self) -> (f32, f32) {
        self.0.levels()
    }

    fn play(&self, clip: tacito_audio::Clip) {
        self.0.play(clip);
    }

    fn stop_playback(&self) {
        self.0.stop_playback();
    }
}

fn main() -> ExitCode {
    let arguments: Vec<String> = env::args().skip(1).collect();
    if arguments.iter().any(|argument| argument == "--version") {
        println!("tacito {VERSION}");
        return ExitCode::SUCCESS;
    }
    let order = Order::from_arguments(&arguments);
    let folders = Folders::current();
    let (sender, messages) = mpsc::channel();
    let Some(links) = system::Links::open(order, &sender) else { return ExitCode::SUCCESS };
    if order == Some(Order::Quit) {
        return ExitCode::SUCCESS;
    }
    log::open(&folders.log_file());
    let heard = sender.clone();
    let sound = Sound::open(move |notice| {
        let _ = heard.send(Message::Sound(notice));
    });
    let parts = Parts {
        desktop: Box::new(Desk::new(links.clone(), &folders, &sender)),
        recorder: Arc::new(Listener(sound)),
        screen: Arc::new(filming::Camera::new(links.clone(), &folders, &sender)),
        secrets: Arc::new(system::Vault::new(&links)),
        folders,
        results: sender.clone(),
        version: VERSION.into(),
    };
    let mut engine = Engine::new(parts);
    engine.start(order == Some(Order::Open));
    if order == Some(Order::Notes) {
        let _ = sender.send(Message::NotesShortcut);
    }
    tacito_engine::run(&mut engine, &messages);
    ExitCode::SUCCESS
}
