use super::Scene;
use base64::Engine;
use base64::engine::general_purpose::STANDARD;
use serde_json::{Value, json};
use std::fs;
use std::path::{Path, PathBuf};
use tauri::WebviewWindow;
use webview2_com::Microsoft::Web::WebView2::Win32::ICoreWebView2Controller;
use webview2_com::{CallDevToolsProtocolMethodCompletedHandler, CoTaskMemPWSTR, Result};

const SHARPNESS: u32 = 2;

pub fn prepare(window: &WebviewWindow, scene: &Scene) -> tauri::Result<()> {
    let screen = json!({
        "width": scene.width.ceil() as u32,
        "height": scene.height.ceil() as u32,
        "deviceScaleFactor": SHARPNESS,
        "mobile": false,
    });
    let clear = json!({ "color": { "r": 0, "g": 0, "b": 0, "a": 0 } });
    ask(window, "Emulation.setDeviceMetricsOverride", screen, stop_if_wrong)?;
    ask(window, "Emulation.setDefaultBackgroundColorOverride", clear, stop_if_wrong)
}

pub fn save(
    window: &WebviewWindow,
    file: PathBuf,
    then: impl FnOnce(std::result::Result<(), String>) + Send + 'static,
) -> tauri::Result<()> {
    ask(window, "Page.captureScreenshot", json!({ "format": "png" }), move |answer| {
        then(answer.and_then(|answer| write(&answer, &file)));
    })
}

fn write(answer: &str, file: &Path) -> std::result::Result<(), String> {
    let answer: Value = serde_json::from_str(answer).map_err(|error| error.to_string())?;
    let picture = answer["data"].as_str().ok_or("the picture is empty")?;
    let picture = STANDARD.decode(picture).map_err(|error| error.to_string())?;
    fs::write(file, picture).map_err(|error| error.to_string())
}

fn stop_if_wrong(answer: std::result::Result<String, String>) {
    if let Err(problem) = answer {
        eprintln!("capture: {problem}");
        std::process::exit(1);
    }
}

fn ask(
    window: &WebviewWindow,
    method: &'static str,
    details: Value,
    then: impl FnOnce(std::result::Result<String, String>) + Send + 'static,
) -> tauri::Result<()> {
    window.with_webview(move |view| {
        if let Err(error) = call(&view.controller(), method, &details, then) {
            stop_if_wrong(Err(format!("{method}: {error}")));
        }
    })
}

fn call(
    controller: &ICoreWebView2Controller,
    method: &'static str,
    details: &Value,
    then: impl FnOnce(std::result::Result<String, String>) + 'static,
) -> Result<()> {
    let handler = CallDevToolsProtocolMethodCompletedHandler::create(Box::new(move |outcome, answer| {
        then(outcome.map(|()| answer).map_err(|error| format!("{method}: {}", error.message())));
        Ok(())
    }));
    let (method, details) =
        (CoTaskMemPWSTR::from(method), CoTaskMemPWSTR::from(details.to_string().as_str()));
    unsafe {
        controller.CoreWebView2()?.CallDevToolsProtocolMethod(
            *method.as_ref().as_pcwstr(),
            *details.as_ref().as_pcwstr(),
            &handler,
        )?;
    }
    Ok(())
}
