use crate::filming::{Area, View};
use std::collections::HashSet;
use tacito_core::config::MeetingApp;
use tacito_core::processes;
use windows::Win32::Foundation::{HWND, LPARAM, RECT};
use windows::Win32::Graphics::Dwm::{DWMWA_CLOAKED, DWMWA_EXTENDED_FRAME_BOUNDS, DwmGetWindowAttribute};
use windows::Win32::Graphics::Gdi::{EnumDisplayMonitors, GetMonitorInfoW, HDC, HMONITOR, MONITORINFO};
use windows::Win32::UI::WindowsAndMessaging::{
    EnumWindows, GetWindowTextW, GetWindowThreadProcessId, IsIconic, IsWindowVisible, MONITORINFOF_PRIMARY,
};
use windows::core::BOOL;

const LONGEST_TITLE: usize = 512;

fn area(place: RECT) -> Area {
    Area {
        x: place.left,
        y: place.top,
        width: u32::try_from(place.right - place.left).unwrap_or(0),
        height: u32::try_from(place.bottom - place.top).unwrap_or(0),
    }
}

unsafe extern "system" fn add_window(window: HWND, list: LPARAM) -> BOOL {
    let list = unsafe { &mut *(list.0 as *mut Vec<HWND>) };
    list.push(window);
    true.into()
}

unsafe extern "system" fn add_screen(screen: HMONITOR, _: HDC, _: *mut RECT, list: LPARAM) -> BOOL {
    let list = unsafe { &mut *(list.0 as *mut Vec<(bool, Area)>) };
    let size = u32::try_from(size_of::<MONITORINFO>()).unwrap_or_default();
    let mut info = MONITORINFO { cbSize: size, ..MONITORINFO::default() };
    if unsafe { GetMonitorInfoW(screen, &mut info) }.as_bool() {
        list.push((info.dwFlags & MONITORINFOF_PRIMARY != 0, area(info.rcMonitor)));
    }
    true.into()
}

fn is_shown(window: HWND) -> bool {
    let mut cloaked = 0_u32;
    let size = u32::try_from(size_of::<u32>()).unwrap_or_default();
    unsafe {
        let _ = DwmGetWindowAttribute(window, DWMWA_CLOAKED, (&raw mut cloaked).cast(), size);
        IsWindowVisible(window).as_bool() && !IsIconic(window).as_bool() && cloaked == 0
    }
}

fn windows() -> Vec<HWND> {
    let mut found: Vec<HWND> = Vec::new();
    let _ = unsafe { EnumWindows(Some(add_window), LPARAM(&raw mut found as isize)) };
    found.retain(|window| is_shown(*window));
    found
}

fn screens() -> Vec<Area> {
    let mut found: Vec<(bool, Area)> = Vec::new();
    let _ = unsafe { EnumDisplayMonitors(None, None, Some(add_screen), LPARAM(&raw mut found as isize)) };
    found.sort_by_key(|(primary, _)| !primary);
    found.into_iter().map(|(_, area)| area).collect()
}

fn title(window: HWND) -> String {
    let mut text = [0_u16; LONGEST_TITLE];
    let length = unsafe { GetWindowTextW(window, &mut text) };
    String::from_utf16_lossy(&text[..usize::try_from(length).unwrap_or(0)])
}

fn place(window: HWND) -> Option<Area> {
    let mut place = RECT::default();
    let size = u32::try_from(size_of::<RECT>()).ok()?;
    let read =
        unsafe { DwmGetWindowAttribute(window, DWMWA_EXTENDED_FRAME_BOUNDS, (&raw mut place).cast(), size) };
    read.ok().map(|()| area(place))
}

fn owner(window: HWND) -> u32 {
    let mut process = 0;
    unsafe { GetWindowThreadProcessId(window, Some(&mut process)) };
    process
}

pub fn window_titles() -> Option<Vec<String>> {
    Some(windows().into_iter().map(title).filter(|title| !title.is_empty()).collect())
}

pub fn view(app: Option<&MeetingApp>) -> Option<View> {
    let screens = screens();
    let windows = app.map(|app| {
        let own: HashSet<u32> = processes::running()
            .into_iter()
            .filter(|process| app.runs_as(&process.name))
            .map(|process| process.id)
            .collect();
        windows()
            .into_iter()
            .filter(|window| own.contains(&owner(*window)))
            .filter_map(place)
            .filter(|area| area.width > 200 && area.height > 150)
            .collect()
    });
    (!screens.is_empty()).then(|| View { screens, windows: windows.unwrap_or_default(), input: grab })
}

pub fn grab(area: Area) -> Vec<String> {
    let size = format!("{}x{}", area.width, area.height);
    let (x, y) = (area.x.to_string(), area.y.to_string());
    ["-f", "gdigrab", "-offset_x", &x, "-offset_y", &y, "-video_size", &size, "-i", "desktop"]
        .map(str::to_owned)
        .into()
}

#[cfg(test)]
mod tests {
    use super::{area, grab, view, window_titles};
    use crate::filming::Area;
    use windows::Win32::Foundation::RECT;

    #[test]
    fn a_screen_at_the_left_of_the_main_one_has_negative_places() {
        let left = area(RECT { left: -1280, top: 0, right: 0, bottom: 720 });
        assert_eq!(left, Area { x: -1280, y: 0, width: 1280, height: 720 });
        assert_eq!(
            grab(left).join(" "),
            "-f gdigrab -offset_x -1280 -offset_y 0 -video_size 1280x720 -i desktop"
        );
    }

    #[test]
    fn the_desktop_is_read() {
        assert!(window_titles().is_some());
        assert!(view(None).is_none_or(|view| view.windows.is_empty() && view.screens[0].width > 0));
    }
}
