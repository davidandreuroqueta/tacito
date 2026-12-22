use tauri::WebviewWindow;
use tokio::sync::oneshot;

pub async fn calendar(window: WebviewWindow) -> Option<String> {
    let (answer, chosen) = oneshot::channel();
    system::ask(&window, answer);
    chosen.await.ok().flatten()
}

#[cfg(target_os = "linux")]
mod system {
    use gtk::glib::MainContext;
    use gtk::prelude::*;
    use gtk::{FileChooserAction, FileChooserNative, FileFilter, ResponseType};
    use tauri::WebviewWindow;
    use tokio::sync::oneshot::Sender;

    pub fn ask(window: &WebviewWindow, answer: Sender<Option<String>>) {
        let parent = window.clone();
        let _ = window.run_on_main_thread(move || {
            MainContext::default().spawn_local(async move {
                let _ = answer.send(choose(&parent).await);
            });
        });
    }

    async fn choose(window: &WebviewWindow) -> Option<String> {
        let parent = window.gtk_window().ok();
        let filter = FileFilter::new();
        filter.set_name(Some("iCalendar (*.ics)"));
        filter.add_pattern("*.ics");
        let dialog = FileChooserNative::new(None, parent.as_ref(), FileChooserAction::Open, None, None);
        dialog.add_filter(filter);
        let accepted = dialog.run_future().await == ResponseType::Accept;
        let path = dialog.filename().filter(|_| accepted);
        dialog.destroy();
        path.map(|path| path.display().to_string())
    }
}

#[cfg(windows)]
mod system {
    use std::thread;
    use tauri::WebviewWindow;
    use tokio::sync::oneshot::Sender;
    use windows::Win32::Foundation::HWND;
    use windows::Win32::System::Com::{
        CLSCTX_INPROC_SERVER, COINIT_APARTMENTTHREADED, CoCreateInstance, CoInitializeEx, CoTaskMemFree,
        CoUninitialize,
    };
    use windows::Win32::UI::Shell::Common::COMDLG_FILTERSPEC;
    use windows::Win32::UI::Shell::{FileOpenDialog, IFileOpenDialog, SIGDN_FILESYSPATH};
    use windows::core::{Result, w};

    pub fn ask(window: &WebviewWindow, answer: Sender<Option<String>>) {
        let owner = window.hwnd().map(|window| window.0 as isize).unwrap_or_default();
        thread::spawn(move || {
            let _ = answer.send(choose(owner).ok());
        });
    }

    fn choose(owner: isize) -> Result<String> {
        unsafe { CoInitializeEx(None, COINIT_APARTMENTTHREADED).ok()? };
        let chosen = show(owner);
        unsafe { CoUninitialize() };
        chosen
    }

    fn show(owner: isize) -> Result<String> {
        let calendars = COMDLG_FILTERSPEC { pszName: w!("iCalendar (*.ics)"), pszSpec: w!("*.ics") };
        unsafe {
            let dialog: IFileOpenDialog = CoCreateInstance(&FileOpenDialog, None, CLSCTX_INPROC_SERVER)?;
            dialog.SetFileTypes(&[calendars])?;
            dialog.Show(Some(HWND(owner as *mut _)))?;
            let path = dialog.GetResult()?.GetDisplayName(SIGDN_FILESYSPATH)?;
            let text = path.to_string();
            CoTaskMemFree(Some(path.0.cast()));
            Ok(text?)
        }
    }
}
