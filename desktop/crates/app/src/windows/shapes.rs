use windows::Win32::Foundation::{HINSTANCE, HWND, LPARAM, LRESULT, WPARAM};
use windows::Win32::Graphics::Gdi::HBRUSH;
use windows::Win32::System::LibraryLoader::GetModuleHandleW;
use windows::Win32::UI::WindowsAndMessaging::{HCURSOR, RegisterClassW, WNDCLASSW};
use windows::core::{PCWSTR, Result};

pub type Procedure = unsafe extern "system" fn(HWND, u32, WPARAM, LPARAM) -> LRESULT;

pub fn wide(text: &str) -> Vec<u16> {
    text.encode_utf16().chain([0]).collect()
}

pub fn fill(target: &mut [u16], text: &str) {
    target.fill(0);
    let room = target.len().saturating_sub(1);
    let mut length = 0;
    for letter in text.chars().take_while(|letter| {
        length += letter.len_utf16();
        length <= room
    }) {
        let start = target.iter().position(|unit| *unit == 0).unwrap_or(0);
        letter.encode_utf16(&mut target[start..]);
    }
}

pub fn instance() -> Result<HINSTANCE> {
    Ok(unsafe { GetModuleHandleW(None)? }.into())
}

pub fn register(name: PCWSTR, procedure: Procedure, cursor: HCURSOR, brush: HBRUSH) -> Result<()> {
    let class = WNDCLASSW {
        lpfnWndProc: Some(procedure),
        hInstance: instance()?,
        lpszClassName: name,
        hCursor: cursor,
        hbrBackground: brush,
        ..WNDCLASSW::default()
    };
    unsafe { RegisterClassW(&class) };
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::{fill, wide};

    #[test]
    fn a_long_text_is_cut_between_letters() {
        let mut room = [9_u16; 5];
        fill(&mut room, "ab");
        assert_eq!(room, [97, 98, 0, 0, 0]);
        fill(&mut room, "abc😀");
        assert_eq!(room, [97, 98, 99, 0, 0]);
        assert_eq!(wide("a"), [97, 0]);
    }
}
