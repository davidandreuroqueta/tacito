use super::screens;
use super::shapes::{instance, register};
use crate::filming::Area;
use crate::region::{PINK, between, borders, chosen, failed, picture};
use std::cell::Cell;
use std::path::Path;
use tacito_core::l10n::Phrase;
use windows::Win32::Foundation::{COLORREF, HWND, LPARAM, LRESULT, POINT, WPARAM};
use windows::Win32::Graphics::Gdi::{BLACK_BRUSH, CreateSolidBrush, GetStockObject, HBRUSH};
use windows::Win32::UI::Input::KeyboardAndMouse::{ReleaseCapture, SetCapture, VK_ESCAPE};
use windows::Win32::UI::WindowsAndMessaging::{
    CreateWindowExW, DefWindowProcW, DestroyWindow, DispatchMessageW, GetCursorPos, GetMessageW,
    GetSystemMetrics, HWND_TOPMOST, IDC_CROSS, LWA_ALPHA, LoadCursorW, PostQuitMessage, SM_CXVIRTUALSCREEN,
    SM_CYVIRTUALSCREEN, SM_XVIRTUALSCREEN, SM_YVIRTUALSCREEN, SW_SHOW, SW_SHOWNOACTIVATE, SWP_NOACTIVATE,
    SetForegroundWindow, SetLayeredWindowAttributes, SetWindowPos, ShowWindow, TranslateMessage,
    WINDOW_EX_STYLE, WM_KEYDOWN, WM_LBUTTONDOWN, WM_LBUTTONUP, WM_MOUSEMOVE, WM_RBUTTONDOWN, WS_EX_LAYERED,
    WS_EX_NOACTIVATE, WS_EX_TOOLWINDOW, WS_EX_TOPMOST, WS_EX_TRANSPARENT, WS_POPUP,
};
use windows::core::{PCWSTR, Result, w};

const GLASS: PCWSTR = w!("TacitoGlass");
const SIDE: PCWSTR = w!("TacitoSide");
const ALMOST_CLEAR: u8 = 1;

#[derive(Clone, Copy, Default)]
struct Drag {
    start: Option<(i32, i32)>,
    sides: [HWND; 4],
    area: Option<Area>,
}

thread_local! {
    static DRAG: Cell<Drag> = Cell::new(Drag::default());
}

pub fn capture(home: &Path) -> std::result::Result<Vec<u8>, Phrase> {
    let area = select().map_err(|error| failed(error.message()))?;
    let Some(area) = area else { return Ok(Vec::new()) };
    picture(home, &screens::grab(area))
}

fn pointer() -> (i32, i32) {
    let mut place = POINT::default();
    let _ = unsafe { GetCursorPos(&mut place) };
    (place.x, place.y)
}

fn blue_green_red(color: u32) -> COLORREF {
    let [_, red, green, blue] = color.to_be_bytes();
    COLORREF(u32::from_be_bytes([0, blue, green, red]))
}

unsafe extern "system" fn procedure(window: HWND, message: u32, word: WPARAM, long: LPARAM) -> LRESULT {
    let mut drag = DRAG.get();
    match message {
        WM_LBUTTONDOWN => {
            drag.start = Some(pointer());
            DRAG.set(drag);
            unsafe { SetCapture(window) };
        }
        WM_MOUSEMOVE => {
            if let Some(start) = drag.start {
                frame(&drag.sides, between(start, pointer()));
            }
        }
        WM_LBUTTONUP => {
            drag.area = drag.start.and_then(|start| chosen(between(start, pointer())));
            DRAG.set(drag);
            unsafe {
                let _ = ReleaseCapture();
                PostQuitMessage(0);
            }
        }
        WM_RBUTTONDOWN => unsafe { PostQuitMessage(0) },
        WM_KEYDOWN if word.0 == usize::from(VK_ESCAPE.0) => unsafe { PostQuitMessage(0) },
        _ => return unsafe { DefWindowProcW(window, message, word, long) },
    }
    LRESULT(0)
}

unsafe extern "system" fn plain(window: HWND, message: u32, word: WPARAM, long: LPARAM) -> LRESULT {
    unsafe { DefWindowProcW(window, message, word, long) }
}

fn frame(sides: &[HWND; 4], area: Area) {
    for (side, border) in sides.iter().zip(borders(area)) {
        let (width, height) = (border.width as i32, border.height as i32);
        let above = Some(HWND_TOPMOST);
        unsafe {
            let _ = SetWindowPos(*side, above, border.x, border.y, width, height, SWP_NOACTIVATE);
            let _ = ShowWindow(*side, SW_SHOWNOACTIVATE);
        }
    }
}

fn window(class: PCWSTR, look: WINDOW_EX_STYLE, area: Area) -> Result<HWND> {
    let look = look | WS_EX_TOPMOST | WS_EX_TOOLWINDOW;
    let (width, height) = (area.width as i32, area.height as i32);
    unsafe {
        CreateWindowExW(
            look,
            class,
            None,
            WS_POPUP,
            area.x,
            area.y,
            width,
            height,
            None,
            None,
            Some(instance()?),
            None,
        )
    }
}

fn whole_desktop() -> Area {
    let side = |metric| unsafe { GetSystemMetrics(metric) };
    Area {
        x: side(SM_XVIRTUALSCREEN),
        y: side(SM_YVIRTUALSCREEN),
        width: u32::try_from(side(SM_CXVIRTUALSCREEN)).unwrap_or(0),
        height: u32::try_from(side(SM_CYVIRTUALSCREEN)).unwrap_or(0),
    }
}

fn select() -> Result<Option<Area>> {
    let cross = unsafe { LoadCursorW(None, IDC_CROSS)? };
    let dark = HBRUSH(unsafe { GetStockObject(BLACK_BRUSH) }.0);
    let pink = unsafe { CreateSolidBrush(blue_green_red(PINK)) };
    register(GLASS, procedure, cross, dark)?;
    register(SIDE, plain, cross, pink)?;
    let mut sides = [HWND::default(); 4];
    for side in &mut sides {
        *side = window(SIDE, WS_EX_NOACTIVATE | WS_EX_TRANSPARENT, Area::default())?;
    }
    DRAG.set(Drag { sides, ..Drag::default() });
    let glass = window(GLASS, WS_EX_LAYERED, whole_desktop())?;
    let mut message = Default::default();
    unsafe {
        SetLayeredWindowAttributes(glass, COLORREF(0), ALMOST_CLEAR, LWA_ALPHA)?;
        let _ = ShowWindow(glass, SW_SHOW);
        let _ = SetForegroundWindow(glass);
        while GetMessageW(&mut message, None, 0, 0).0 > 0 {
            let _ = TranslateMessage(&message);
            DispatchMessageW(&message);
        }
        for window in sides.into_iter().chain([glass]) {
            let _ = DestroyWindow(window);
        }
    }
    Ok(DRAG.get().area)
}

#[cfg(test)]
mod tests {
    use super::{PINK, blue_green_red};

    #[test]
    fn windows_orders_the_colors_the_other_way() {
        assert_eq!(blue_green_red(PINK).0, 0x0055_2DFF);
    }
}
