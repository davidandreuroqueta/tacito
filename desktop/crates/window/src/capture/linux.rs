use super::Scene;
use gtk::gdk;
use std::path::{Path, PathBuf};
use tauri::WebviewWindow;
use webkit2gtk::{SnapshotOptions, SnapshotRegion, WebViewExt};

pub fn prepare(_: &WebviewWindow, _: &Scene) -> tauri::Result<()> {
    Ok(())
}

pub fn save(
    window: &WebviewWindow,
    file: PathBuf,
    then: impl FnOnce(Result<(), String>) + Send + 'static,
) -> tauri::Result<()> {
    window.with_webview(move |view| {
        let options = SnapshotOptions::TRANSPARENT_BACKGROUND;
        let nothing = None::<&gtk::gio::Cancellable>;
        view.inner().snapshot(SnapshotRegion::Visible, options, nothing, move |surface| {
            then(surface.map_err(|error| error.to_string()).and_then(|surface| write(&surface, &file)));
        });
    })
}

fn write(surface: &gtk::cairo::Surface, file: &Path) -> Result<(), String> {
    let image =
        gtk::cairo::ImageSurface::try_from(surface.clone()).map_err(|_| "the picture is not an image")?;
    let picture = gdk::pixbuf_get_from_surface(surface, 0, 0, image.width(), image.height());
    let picture = picture.ok_or("the picture is empty")?;
    picture.savev(file, "png", &[]).map_err(|error| error.to_string())
}
