#![cfg_attr(windows, windows_subsystem = "windows")]

mod capture;
mod chooser;
mod desktop;
mod link;
mod order;
mod picture;
mod place;
mod windows;

use link::Link;
use order::Order;
use serde_json::Value;
use std::io::{BufRead, stdin};
use std::thread;
use tauri::ipc::Response;
use tauri::{AppHandle, Emitter, Manager, RunEvent, State, WebviewWindow};
use windows::Windows;

#[tauri::command]
async fn call(link: State<'_, Link>, method: String, params: Value) -> Result<Value, String> {
    link.call(&method, params).await
}

#[tauri::command]
async fn picture(folder: String, path: String) -> Result<Response, String> {
    picture::read(&folder, &path).map(Response::new).map_err(|error| error.to_string())
}

#[tauri::command]
async fn choose_calendar(window: WebviewWindow) -> Option<String> {
    chooser::calendar(window).await
}

#[tauri::command]
fn fit(window: WebviewWindow, height: f64) -> Result<(), String> {
    windows::fit(&window, height).map_err(|error| error.to_string())
}

fn obey(app: &AppHandle, order: Order) {
    let windows = app.state::<Windows>();
    if let Some(hidden) = order.hides_when_sharing() {
        windows.hide_when_sharing(app, hidden);
    }
    let done = match order {
        Order::Show { name, arguments, place, turn } => {
            windows.show(app, &name, windows::Shown { arguments, place, turn })
        }
        Order::Hide { name } => windows::close(app, &name),
        Order::Answer { id, outcome } => {
            app.state::<Link>().answer(id, outcome);
            Ok(())
        }
        Order::Event(message) => app.emit("message", message),
    };
    if let Err(error) = done {
        eprintln!("an order was not obeyed: {error}");
    }
}

fn listen(app: &AppHandle) {
    for line in stdin().lock().lines().map_while(Result::ok) {
        let Some(order) = Order::read(&line) else { continue };
        match order {
            Order::Show { .. } | Order::Hide { .. } => {
                let target = app.clone();
                let _ = app.run_on_main_thread(move || obey(&target, order));
            }
            _ => obey(app, order),
        }
    }
    let target = app.clone();
    let _ = app.run_on_main_thread(move || {
        windows::remember_all(&target);
        target.exit(0);
    });
}

fn main() -> tauri::Result<()> {
    let session = capture::session();
    let capturing = session.is_some();
    let builder = session.into_iter().fold(tauri::Builder::default(), tauri::Builder::manage);
    let app = builder
        .manage(Link::default())
        .manage(Windows::default())
        .invoke_handler(tauri::generate_handler![call, picture, choose_calendar, fit, capture::captured])
        .on_window_event(windows::happened)
        .setup(move |app| {
            desktop::follow_settings();
            if capturing {
                return Ok(capture::start(app.handle())?);
            }
            let handle = app.handle().clone();
            thread::spawn(move || listen(&handle));
            Ok(())
        })
        .build(tauri::generate_context!())?;
    app.run(|_, event| {
        if let RunEvent::ExitRequested { api, code: None, .. } = event {
            api.prevent_exit();
        }
    });
    Ok(())
}
