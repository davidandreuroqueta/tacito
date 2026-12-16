mod autostart;
mod hub;
mod machine;
mod menu;
mod notices;
mod region;
mod screens;
mod shapes;
mod vault;

pub use autostart::{login_item, set_login_item};
pub use machine::{free_memory, open, running_programs};
pub use screens::window_titles;
pub use vault::Vault;

use crate::filming::View;
use crate::order::Order;
use hub::Hub;
use notices::Notices;
use std::path::Path;
use std::sync::Arc;
use std::sync::mpsc::Sender;
use std::thread;
use tacito_core::config::MeetingApp;
use tacito_core::l10n::Phrase;
use tacito_core::{log, phrase};
use tacito_engine::{Message, Notification, Reach, Tray};
use windows::Win32::UI::HiDpi::{DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2, SetProcessDpiAwarenessContext};

pub const SHORTCUT_LABEL: &str = "Ctrl+Alt+N";

struct Inner {
    notices: Notices,
    hub: Hub,
    engine: Sender<Message>,
}

#[derive(Clone)]
pub struct Links(Arc<Inner>);

pub fn screen_problem() -> Option<Phrase> {
    None
}

impl Links {
    pub fn open(order: Option<Order>, engine: &Sender<Message>) -> Option<Links> {
        if !hub::claim(order) {
            return None;
        }
        let aware = unsafe { SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2) };
        if let Err(error) = aware {
            log!("screens: {error}");
        }
        let hub = if order == Some(Order::Quit) { Hub::idle() } else { Hub::start(engine) };
        Some(Links(Arc::new(Inner { notices: Notices::new(engine), hub, engine: engine.clone() })))
    }

    pub fn show_tray(&self, tray: &Tray) {
        self.0.hub.show(tray);
    }

    pub fn tray(&self) -> Reach {
        self.0.hub.tray()
    }

    pub fn notify(&self, notification: &Notification) {
        self.0.notices.show(notification);
    }

    pub fn withdraw(&self, id: &str) {
        self.0.notices.withdraw(id);
    }

    pub fn notifications(&self) -> Reach {
        self.0.notices.reach()
    }

    pub fn shortcut(&self) -> Reach {
        self.0.hub.shortcut()
    }

    pub fn reveal(&self, path: &Path) {
        machine::reveal(path);
    }

    pub fn view(&self, app: Option<&MeetingApp>) -> Result<View, Phrase> {
        screens::view(app).ok_or_else(|| phrase!("there are no screens"))
    }

    pub fn capture_region(&self, home: &Path) -> Result<(), Phrase> {
        let (engine, home) = (self.0.engine.clone(), home.to_path_buf());
        thread::spawn(move || drop(engine.send(Message::Region(region::capture(&home)))));
        Ok(())
    }
}
