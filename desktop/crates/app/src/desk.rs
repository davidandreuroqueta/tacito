use crate::child::Windows;
use crate::system::{self, Links};
use crate::titles;
use serde_json::Value;
use std::collections::BTreeSet;
use std::env;
use std::path::{Path, PathBuf};
use std::sync::mpsc::Sender;
use tacito_core::l10n::Phrase;
use tacito_core::phrase;
use tacito_core::platform::{Folders, find_program};
use tacito_engine::{Desktop, Facts, Message, Notification, Reach, Tray, WindowSight};

const WINDOW_PROGRAM: &str = "tacito-window";

pub struct Desk {
    links: Links,
    windows: Windows,
    home: PathBuf,
}

pub fn window_program() -> PathBuf {
    let file = format!("{WINDOW_PROGRAM}{}", env::consts::EXE_SUFFIX);
    let beside =
        env::current_exe().ok().and_then(|program| program.parent().map(|folder| folder.join(&file)));
    beside.unwrap_or_else(|| PathBuf::from(file))
}

pub fn screen_reach(home: &Path) -> Reach {
    if let Some(problem) = system::screen_problem() {
        return Reach::Missing(problem);
    }
    match find_program("ffmpeg", home) {
        Some(_) => Reach::Works,
        None => Reach::Missing(phrase!("ffmpeg is missing: install it to record the screen")),
    }
}

impl Desk {
    pub fn new(links: Links, folders: &Folders, engine: &Sender<Message>) -> Desk {
        Desk { links, windows: Windows::new(window_program(), engine.clone()), home: folders.home.clone() }
    }
}

impl Desktop for Desk {
    fn show_tray(&mut self, tray: &Tray) {
        self.links.show_tray(tray);
    }

    fn notify(&mut self, notification: &Notification) {
        self.links.notify(notification);
    }

    fn withdraw(&mut self, id: &str) {
        self.links.withdraw(id);
    }

    fn show_window(&mut self, name: &str, arguments: Value, place: Option<&Value>) {
        self.windows.show(name, &arguments, place);
    }

    fn hide_window(&mut self, name: &str) {
        self.windows.hide(name);
    }

    fn window_closed(&mut self, name: &str, turn: u64) -> bool {
        self.windows.closed(name, turn)
    }

    fn windows_gone(&mut self) {
        self.windows.close();
    }

    fn send(&mut self, message: Value) {
        self.windows.send(&message);
    }

    fn close_windows(&mut self) {
        self.windows.close_and_wait();
    }

    fn open(&mut self, target: &str) -> Result<(), Phrase> {
        system::open(target)
    }

    fn reveal(&mut self, path: &Path) {
        self.links.reveal(path);
    }

    fn set_login_item(&mut self, enabled: bool) -> Result<(), Phrase> {
        system::set_login_item(enabled)
    }

    fn capture_region(&mut self) -> Result<(), Phrase> {
        self.links.capture_region(&self.home)
    }

    fn running_programs(&self) -> BTreeSet<String> {
        system::running_programs()
    }

    fn meeting_window(&self) -> WindowSight {
        titles::sight(system::window_titles())
    }

    fn free_memory(&self) -> Option<u64> {
        system::free_memory()
    }

    fn facts(&self) -> Facts {
        Facts {
            notifications: self.links.notifications(),
            shortcut: self.links.shortcut(),
            shortcut_label: system::SHORTCUT_LABEL.into(),
            screen: screen_reach(&self.home),
            tray: self.links.tray(),
            login_item: system::login_item(),
        }
    }
}
