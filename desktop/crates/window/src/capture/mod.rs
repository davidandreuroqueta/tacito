#[cfg(target_os = "linux")]
#[path = "linux.rs"]
mod system;
#[cfg(windows)]
#[path = "windows.rs"]
mod system;

use serde::Deserialize;
use std::path::PathBuf;
use std::sync::{Mutex, PoisonError};
use std::{env, fs, thread};
use tauri::utils::config::Color;
use tauri::{AppHandle, Manager, State, WebviewUrl, WebviewWindow, WebviewWindowBuilder};

const FOLDER: &str = "TACITO_CAPTURE_PANEL";
const LANGUAGE: &str = "TACITO_CAPTURE_LANG";
const SHARPNESS: f64 = if cfg!(windows) { 2.0 } else { 1.0 };
const CLEAR: Color = Color(0, 0, 0, 0);
const LIST: &str = "list";

#[derive(Clone, Debug, Deserialize, PartialEq)]
pub struct Scene {
    name: String,
    width: f64,
    height: f64,
}

pub struct Session {
    folder: PathBuf,
    language: &'static str,
    left: Mutex<Vec<Scene>>,
}

impl Session {
    fn take(&self) -> Option<Scene> {
        self.left.lock().unwrap_or_else(PoisonError::into_inner).pop()
    }

    fn keep(&self, mut scenes: Vec<Scene>) {
        scenes.reverse();
        *self.left.lock().unwrap_or_else(PoisonError::into_inner) = scenes;
    }
}

fn language(asked: Option<String>) -> &'static str {
    if asked.is_some_and(|code| code.starts_with("es")) { "es" } else { "en" }
}

pub fn session() -> Option<Session> {
    let folder = env::var_os(FOLDER).filter(|folder| !folder.is_empty())?;
    let language = language(env::var(LANGUAGE).ok());
    Some(Session { folder: folder.into(), language, left: Mutex::default() })
}

pub fn start(app: &AppHandle) -> tauri::Result<()> {
    let session = app.state::<Session>();
    fs::create_dir_all(&session.folder)?;
    paint(app, session.language, &Scene { name: LIST.into(), width: 100.0, height: 100.0 })
}

fn paint(app: &AppHandle, language: &str, scene: &Scene) -> tauri::Result<()> {
    let address = format!("index.html?capture={}&lang={language}", scene.name);
    let window =
        WebviewWindowBuilder::new(app, format!("capture-{}", scene.name), WebviewUrl::App(address.into()))
            .title("T\u{e1}cito")
            .inner_size(scene.width * SHARPNESS, scene.height * SHARPNESS)
            .decorations(false)
            .transparent(true)
            .background_color(CLEAR)
            .shadow(false)
            .focused(false)
            .build()?;
    window.set_zoom(SHARPNESS)
}

#[tauri::command]
pub fn captured(
    app: AppHandle,
    window: WebviewWindow,
    session: State<'_, Session>,
    scenes: Option<Vec<Scene>>,
) -> Result<(), String> {
    if let Some(scenes) = scenes {
        session.keep(scenes);
        advance(app, window, Ok(()));
        return Ok(());
    }
    let name = window.label().trim_start_matches("capture-");
    let file = session.folder.join(format!("{name}.png"));
    let painted = window.clone();
    system::save(&window, file, move |saved| advance(app, painted, saved)).map_err(|error| error.to_string())
}

fn advance(app: AppHandle, finished: WebviewWindow, saved: Result<(), String>) {
    thread::spawn(move || {
        if let Err(problem) = saved.and_then(|()| paint_next(&app, &finished)) {
            eprintln!("capture: {problem}");
            app.exit(1);
        }
    });
}

fn paint_next(app: &AppHandle, finished: &WebviewWindow) -> Result<(), String> {
    let session = app.state::<Session>();
    match session.take() {
        Some(scene) => paint(app, session.language, &scene)
            .and_then(|()| finished.destroy())
            .map_err(|error| error.to_string()),
        None => {
            app.exit(0);
            Ok(())
        }
    }
}

#[cfg(test)]
mod tests {
    use super::{Scene, Session, language};
    use serde_json::json;

    #[test]
    fn the_scenes_are_painted_in_their_order() {
        let listed = json!([{"name": "a", "width": 1, "height": 2}, {"name": "b", "width": 3, "height": 4}]);
        let session = Session { folder: "".into(), language: "en", left: Vec::new().into() };
        session.keep(serde_json::from_value::<Vec<Scene>>(listed).unwrap());
        let names: Vec<String> = std::iter::from_fn(|| session.take()).map(|scene| scene.name).collect();
        assert_eq!(names, ["a", "b"]);
    }

    #[test]
    fn the_language_is_english_unless_spanish_is_asked_for() {
        assert_eq!(language(Some("es_ES".into())), "es");
        assert_eq!((language(Some("fr".into())), language(None)), ("en", "en"));
    }
}
