use crate::link::Link;
use crate::place::{Look, Place};
use serde_json::{Value, json};
use std::collections::HashMap;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Mutex, MutexGuard, PoisonError};
use tauri::utils::config::Color;
use tauri::webview::PageLoadEvent;
use tauri::{
    AppHandle, Emitter, LogicalPosition, LogicalSize, Manager, Monitor, Theme, WebviewUrl, WebviewWindow,
    WebviewWindowBuilder, Window, WindowEvent,
};

const LIGHT: Color = Color(0xF7, 0xF7, 0xF8, 0xFF);
const DARK: Color = Color(0x1C, 0x1C, 0x23, 0xFF);
const TALLEST: f64 = 0.9;

#[derive(Clone)]
pub struct Shown {
    pub arguments: Value,
    pub place: Value,
    pub turn: u64,
}

#[derive(Default)]
struct Opened {
    turn: u64,
    closing: bool,
    again: Option<Shown>,
}

pub struct Windows {
    opened: Mutex<HashMap<String, Opened>>,
    hidden: AtomicBool,
}

impl Default for Windows {
    fn default() -> Windows {
        Windows { opened: Mutex::default(), hidden: AtomicBool::new(true) }
    }
}

impl Windows {
    fn opened(&self) -> MutexGuard<'_, HashMap<String, Opened>> {
        self.opened.lock().unwrap_or_else(PoisonError::into_inner)
    }

    pub fn show(&self, app: &AppHandle, name: &str, shown: Shown) -> tauri::Result<()> {
        let window = app.get_webview_window(name);
        {
            let mut opened = self.opened();
            let entry = opened.entry(name.to_owned()).or_default();
            entry.turn = shown.turn;
            if window.is_some() && entry.closing {
                entry.again = Some(shown);
                return Ok(());
            }
        }
        match window {
            Some(window) => bring(&window, &shown),
            None => open(app, name, &shown, self.hidden.load(Ordering::Relaxed)),
        }
    }

    pub fn hide_when_sharing(&self, app: &AppHandle, hidden: bool) {
        if self.hidden.swap(hidden, Ordering::Relaxed) == hidden {
            return;
        }
        if let Some(notes) = app.get_webview_window("notes") {
            let _ = notes.set_content_protected(hidden);
        }
    }

    fn closing(&self, name: &str) {
        if let Some(entry) = self.opened().get_mut(name) {
            entry.closing = true;
        }
    }

    fn closed(&self, name: &str) -> Option<Opened> {
        self.opened().remove(name)
    }
}

pub fn happened(window: &Window, event: &WindowEvent) {
    let app = window.app_handle();
    let name = window.label();
    match event {
        WindowEvent::CloseRequested { .. } => {
            if let Some(window) = app.get_webview_window(name) {
                remember(&window);
            }
            app.state::<Windows>().closing(name);
        }
        WindowEvent::Destroyed => {
            let Some(opened) = app.state::<Windows>().closed(name) else { return };
            match opened.again {
                Some(shown) => reopen(app, name, shown),
                None => {
                    app.state::<Link>().tell("window.closed", &json!({"window": name, "turn": opened.turn}))
                }
            }
        }
        _ => {}
    }
}

fn reopen(app: &AppHandle, name: &str, shown: Shown) {
    let (target, name) = (app.clone(), name.to_owned());
    let _ = app.run_on_main_thread(move || {
        if let Err(error) = target.state::<Windows>().show(&target, &name, shown) {
            eprintln!("{name} did not open again: {error}");
        }
    });
}

pub fn close(app: &AppHandle, name: &str) -> tauri::Result<()> {
    app.get_webview_window(name).map_or(Ok(()), |window| window.close())
}

pub fn fit(window: &WebviewWindow, height: f64) -> tauri::Result<()> {
    let Some(look) = Look::of(window.label()) else { return Ok(()) };
    let tallest = window.current_monitor()?.map_or(height, |screen| area(&screen).height * TALLEST);
    let size = LogicalSize::new(look.size.0, height.min(tallest).max(1.0));
    window.set_min_size(Some(size))?;
    window.set_max_size(Some(size))?;
    window.set_size(size)
}

pub fn remember_all(app: &AppHandle) {
    for window in app.webview_windows().values() {
        remember(window);
    }
}

fn remember(window: &WebviewWindow) {
    let name = window.label();
    if !Look::of(name).is_some_and(|look| look.remembered) {
        return;
    }
    if let Ok(place) = place_of(window) {
        window.state::<Link>().tell("window.moved", &json!({"window": name, "place": place}));
    }
}

fn place_of(window: &WebviewWindow) -> tauri::Result<Place> {
    let scale = window.scale_factor()?;
    let position = window.outer_position()?.to_logical::<f64>(scale);
    let size = window.inner_size()?.to_logical::<f64>(scale);
    let maximized = window.is_maximized()?;
    Ok(Place { x: position.x, y: position.y, width: size.width, height: size.height, maximized })
}

fn area(screen: &Monitor) -> Place {
    let scale = screen.scale_factor();
    let position = screen.work_area().position.to_logical::<f64>(scale);
    let size = screen.work_area().size.to_logical::<f64>(scale);
    Place { x: position.x, y: position.y, width: size.width, height: size.height, maximized: false }
}

fn screens(app: &AppHandle) -> Vec<Place> {
    let first = app.primary_monitor().ok().flatten();
    let others = app.available_monitors().unwrap_or_default();
    first.iter().chain(&others).map(area).collect()
}

fn bring(window: &WebviewWindow, shown: &Shown) -> tauri::Result<()> {
    window.emit_to(window.label(), "message", json!({"event": "shown", "data": shown.arguments}))?;
    window.unminimize()?;
    window.show()?;
    if window.label() == "prompt" { Ok(()) } else { window.set_focus() }
}

#[cfg(target_os = "linux")]
pub fn space_letters_evenly() {
    use gtk::prelude::GtkSettingsExt;
    if let Some(settings) = gtk::Settings::default() {
        settings.set_gtk_xft_hinting(0);
        settings.set_gtk_xft_hintstyle(Some("hintnone"));
    }
}

#[cfg(not(target_os = "linux"))]
pub fn space_letters_evenly() {}

#[cfg(target_os = "linux")]
fn draws_transparency() -> bool {
    gtk::gdk::Screen::default().is_none_or(|screen| screen.is_composited())
}

#[cfg(not(target_os = "linux"))]
fn draws_transparency() -> bool {
    true
}

fn address(name: &str, arguments: &Value, rounded: bool) -> String {
    let arguments = if arguments.is_object() { arguments.to_string() } else { "{}".to_owned() };
    let encoded: String =
        arguments
            .bytes()
            .map(|byte| {
                if byte.is_ascii_alphanumeric() {
                    char::from(byte).to_string()
                } else {
                    format!("%{byte:02X}")
                }
            })
            .collect();
    let corners = if rounded { "round" } else { "square" };
    format!("index.html?window={name}&corners={corners}&opened={encoded}")
}

fn open(app: &AppHandle, name: &str, shown: &Shown, hidden: bool) -> tauri::Result<()> {
    let Some(look) = Look::of(name) else { return Ok(()) };
    let last = serde_json::from_value(shown.place.clone()).ok();
    let place = look.place(last, &screens(app));
    let url = WebviewUrl::App(address(name, &shown.arguments, draws_transparency()).into());
    let mut builder = WebviewWindowBuilder::new(app, name, url)
        .title("Tácito")
        .visible(false)
        .resizable(look.resizable || cfg!(target_os = "linux"))
        .maximizable(look.resizable)
        .inner_size(look.size.0, look.size.1)
        .min_inner_size(look.smallest.0, look.smallest.1)
        .disable_drag_drop_handler()
        .on_page_load(|window, page| {
            if page.event() == PageLoadEvent::Finished {
                let _ = window.show();
            }
        });
    if let Some(place) = place {
        builder = builder
            .inner_size(place.width, place.height)
            .position(place.x, place.y)
            .maximized(place.maximized);
    }
    if look.floating {
        builder = builder
            .decorations(false)
            .transparent(true)
            .shadow(false)
            .always_on_top(true)
            .skip_taskbar(true)
            .visible_on_all_workspaces(true)
            .content_protected(hidden || name == "prompt")
            .focused(name != "prompt");
    }
    let window = builder.build()?;
    if !look.floating {
        let dark = window.theme().is_ok_and(|theme| theme == Theme::Dark);
        window.set_background_color(Some(if dark { DARK } else { LIGHT }))?;
    }
    if let Some(place) = place {
        window.set_position(LogicalPosition::new(place.x, place.y))?;
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::address;
    use serde_json::{Value, json};

    #[test]
    fn the_arguments_travel_encoded_in_the_address() {
        let encoded = address("main", &json!({"meeting": "/a&b é"}), true);
        assert_eq!(
            encoded,
            "index.html?window=main&corners=round&opened=%7B%22meeting%22%3A%22%2Fa%26b%20%C3%A9%22%7D"
        );
        assert_eq!(
            address("notes", &Value::Null, false),
            "index.html?window=notes&corners=square&opened=%7B%7D"
        );
    }
}
