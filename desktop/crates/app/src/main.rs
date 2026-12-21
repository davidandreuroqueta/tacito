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
use std::process::{Command, ExitCode, Stdio};
use std::sync::Arc;
use std::sync::mpsc;
use tacito_audio::Sound;
use tacito_core::l10n::Phrase;
use tacito_core::log;
use tacito_core::platform::Folders;
use tacito_engine::{Engine, Message, Parts, Recorder};

const CAPTURE: &str = "TACITO_CAPTURE_PANEL";
const CAPTURE_DRAWING: [(&str, &str); 2] = [("WEBKIT_DISABLE_COMPOSITING_MODE", "1"), ("GDK_SCALE", "2")];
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

fn capture_panels() -> ExitCode {
    let mut program = Command::new(desk::window_program());
    program.envs(CAPTURE_DRAWING).stdin(Stdio::null());
    let painted = program.status().is_ok_and(|status| status.success());
    if painted { ExitCode::SUCCESS } else { ExitCode::FAILURE }
}

fn set_up(folders: &Folders) -> ExitCode {
    log::open(&folders.log_file());
    let Err(problem) = tacito_engine::set_up(folders, VERSION) else { return ExitCode::SUCCESS };
    log!("setup: {}", problem.english);
    eprintln!("{}", problem.english);
    ExitCode::FAILURE
}

fn main() -> ExitCode {
    let arguments: Vec<String> = env::args().skip(1).collect();
    if arguments.iter().any(|argument| argument == "--version") {
        println!("tacito {VERSION}");
        return ExitCode::SUCCESS;
    }
    if env::var_os(CAPTURE).is_some_and(|folder| !folder.is_empty()) {
        return capture_panels();
    }
    let folders = Folders::current();
    if arguments.iter().any(|argument| argument == "--set-up") {
        return set_up(&folders);
    }
    let order = Order::from_arguments(&arguments);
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
