use crate::menu::Tray;
use serde_json::Value;
use std::collections::BTreeSet;
use std::path::Path;
use tacito_audio::{CaptureRequest, Captured, Clip};
use tacito_core::config::MeetingApp;
use tacito_core::l10n::Phrase;

pub trait Recorder: Send + Sync {
    fn start(&self, request: CaptureRequest) -> Result<(), Phrase>;
    fn stop(&self) -> Captured;
    fn levels(&self) -> (f32, f32);
    fn play(&self, clip: Clip);
    fn stop_playback(&self);
}

pub trait Screen: Send + Sync {
    fn start(&self, file: &Path, app: Option<&MeetingApp>) -> Result<(), Phrase>;
    fn stop(&self) -> Option<Value>;
}

pub trait Secrets: Send + Sync {
    fn read(&self, account: &str) -> Result<Option<String>, Phrase>;
    fn write(&self, account: &str, secret: Option<&str>) -> Result<(), Phrase>;
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Notification {
    pub id: String,
    pub title: String,
    pub body: String,
    pub actions: Vec<(String, String)>,
    pub urgent: bool,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum WindowSight {
    Meeting,
    Nothing,
    Unknown,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Reach {
    Works,
    Missing(Phrase),
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Facts {
    pub notifications: Reach,
    pub shortcut: Reach,
    pub shortcut_label: String,
    pub screen: Reach,
    pub tray: Reach,
    pub login_item: Option<bool>,
}

pub trait Desktop {
    fn show_tray(&mut self, tray: &Tray);
    fn notify(&mut self, notification: &Notification);
    fn withdraw(&mut self, id: &str);
    fn show_window(&mut self, name: &str, arguments: Value, place: Option<&Value>);
    fn hide_window(&mut self, name: &str);
    fn window_closed(&mut self, name: &str, turn: u64) -> bool;
    fn windows_gone(&mut self);
    fn send(&mut self, message: Value);
    fn close_windows(&mut self);
    fn open(&mut self, target: &str) -> Result<(), Phrase>;
    fn reveal(&mut self, path: &Path);
    fn set_login_item(&mut self, enabled: bool) -> Result<(), Phrase>;
    fn capture_region(&mut self) -> Result<(), Phrase>;
    fn running_programs(&self) -> BTreeSet<String>;
    fn meeting_window(&self) -> WindowSight;
    fn free_memory(&self) -> Option<u64>;
    fn facts(&self) -> Facts;
}
