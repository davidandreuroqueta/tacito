use std::path::{Path, PathBuf};
use tauri::WebviewWindow;
use webview2_com::CapturePreviewCompletedHandler;
use webview2_com::Microsoft::Web::WebView2::Win32::{
    COREWEBVIEW2_CAPTURE_PREVIEW_IMAGE_FORMAT_PNG, ICoreWebView2Controller,
};
use windows::Win32::Storage::FileSystem::FILE_ATTRIBUTE_NORMAL;
use windows::Win32::System::Com::{STGM_CREATE, STGM_READWRITE};
use windows::Win32::UI::Shell::SHCreateStreamOnFileEx;
use windows::core::{HSTRING, Result};

pub fn save(
    window: &WebviewWindow,
    file: PathBuf,
    then: impl FnOnce(std::result::Result<(), String>) + Send + 'static,
) -> tauri::Result<()> {
    window.with_webview(move |view| {
        let controller = view.controller();
        if let Err(error) = preview(&controller, &file, then) {
            eprintln!("capture: {error}");
            std::process::exit(1);
        }
    })
}

fn preview(
    controller: &ICoreWebView2Controller,
    file: &Path,
    then: impl FnOnce(std::result::Result<(), String>) + 'static,
) -> Result<()> {
    let file = HSTRING::from(file);
    let access = (STGM_CREATE | STGM_READWRITE).0;
    unsafe {
        let stream = SHCreateStreamOnFileEx(&file, access, FILE_ATTRIBUTE_NORMAL.0, true, None)?;
        let kept = stream.clone();
        let handler = CapturePreviewCompletedHandler::create(Box::new(move |outcome| {
            drop(kept);
            then(outcome.map_err(|error| error.message()));
            Ok(())
        }));
        controller.CoreWebView2()?.CapturePreview(
            COREWEBVIEW2_CAPTURE_PREVIEW_IMAGE_FORMAT_PNG,
            &stream,
            &handler,
        )
    }
}
