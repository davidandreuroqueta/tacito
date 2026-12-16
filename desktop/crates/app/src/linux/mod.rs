mod autostart;
mod bus;
mod hotkey;
mod machine;
mod notices;
mod portal;
mod region;
mod tray;
mod vault;
mod x11;

pub use autostart::{login_item, set_login_item};
pub use machine::{free_memory, open, running_programs};
pub use vault::Vault;

use crate::filming::View;
use crate::order::Order;
use notices::Notices;
use std::env;
use std::path::Path;
use std::sync::mpsc::Sender;
use std::sync::{Arc, Mutex, PoisonError};
use std::thread;
use tacito_core::config::MeetingApp;
use tacito_core::l10n::Phrase;
use tacito_core::{log, phrase};
use tacito_engine::{Message, Notification, Reach, Tray};
use tray::TrayIcon;
use zbus::blocking::Connection;

pub const SHORTCUT_LABEL: &str = "Ctrl+Alt+N";

struct Inner {
    connection: Option<Connection>,
    notices: Arc<Notices>,
    tray: TrayIcon,
    shortcut: Arc<Mutex<Reach>>,
    engine: Sender<Message>,
}

#[derive(Clone)]
pub struct Links(Arc<Inner>);

pub fn is_wayland() -> bool {
    let set = |name: &str| env::var_os(name).is_some_and(|value| !value.is_empty());
    set("WAYLAND_DISPLAY") || env::var("XDG_SESSION_TYPE").is_ok_and(|kind| kind == "wayland")
}

pub fn screen_problem() -> Option<Phrase> {
    is_wayland().then(|| phrase!("The screen can only be recorded in an X11 session, not in Wayland"))
}

pub fn window_titles() -> Option<Vec<String>> {
    if is_wayland() { None } else { x11::titles() }
}

fn no_session_bus() -> Phrase {
    phrase!("This session has no D-Bus session bus")
}

impl Links {
    pub fn open(order: Option<Order>, engine: &Sender<Message>) -> Option<Links> {
        let connection = match bus::claim(order, engine) {
            bus::Claim::First(connection) => Some(connection),
            bus::Claim::Alone => None,
            bus::Claim::Delivered => return None,
        };
        if order != Some(Order::Quit) {
            bus::quit_on_signals(engine);
        }
        let notices = Arc::new(Notices::new(connection.clone()));
        let shortcut = Arc::new(Mutex::new(Reach::Missing(no_session_bus())));
        if let Some(connection) = &connection {
            bus::listen(connection, &notices, engine);
        }
        let tray = TrayIcon::new(connection.as_ref(), engine);
        let links = Links(Arc::new(Inner { connection, notices, tray, shortcut, engine: engine.clone() }));
        links.grab_shortcut();
        Some(links)
    }

    fn grab_shortcut(&self) {
        let links = self.clone();
        let grab = move || {
            let found = |reach: Reach| {
                *links.0.shortcut.lock().unwrap_or_else(PoisonError::into_inner) = reach;
                let _ = links.0.engine.send(Message::Done(Box::new(|_| {})));
            };
            match (&links.0.connection, is_wayland()) {
                (Some(connection), true) => found(portal::bind_shortcut(connection, &links.0.engine)),
                (None, true) => found(Reach::Missing(no_session_bus())),
                (_, false) => hotkey::watch(&links.0.engine, found),
            }
        };
        if let Err(error) = thread::Builder::new().name("shortcut".into()).stack_size(256 * 1024).spawn(grab)
        {
            log!("shortcut: {error}");
        }
    }

    pub fn show_tray(&self, tray: &Tray) {
        self.0.tray.show(tray);
    }

    pub fn tray(&self) -> Reach {
        self.0.tray.reach()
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
        self.0.shortcut.lock().unwrap_or_else(PoisonError::into_inner).clone()
    }

    pub fn reveal(&self, path: &Path) {
        machine::reveal(self.0.connection.as_ref(), path);
    }

    pub fn view(&self, app: Option<&MeetingApp>) -> Result<View, Phrase> {
        x11::view(app).ok_or_else(|| phrase!("there are no screens"))
    }

    pub fn capture_region(&self, home: &Path) -> Result<(), Phrase> {
        let (links, home) = (self.clone(), home.to_path_buf());
        thread::spawn(move || {
            let image = match (&links.0.connection, is_wayland()) {
                (Some(connection), true) => portal::screenshot(connection),
                (None, true) => Err(no_session_bus()),
                (_, false) => region::capture(&home),
            };
            let _ = links.0.engine.send(Message::Region(image));
        });
        Ok(())
    }

    pub fn connection(&self) -> Option<Connection> {
        self.0.connection.clone()
    }
}
