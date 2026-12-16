use super::shapes::wide;
use crate::icon::Picture;
use tacito_engine::{Entry, MenuAction};
use windows::Win32::Foundation::HWND;
use windows::Win32::Graphics::Gdi::{CreateBitmap, DeleteObject};
use windows::Win32::UI::WindowsAndMessaging::{
    AppendMenuW, CreateIconIndirect, CreatePopupMenu, DestroyMenu, GetCursorPos, HICON, HMENU, ICONINFO,
    MENU_ITEM_FLAGS, MF_CHECKED, MF_GRAYED, MF_POPUP, MF_SEPARATOR, MF_STRING, PostMessageW,
    SetForegroundWindow, TPM_BOTTOMALIGN, TPM_NONOTIFY, TPM_RETURNCMD, TPM_RIGHTBUTTON, TrackPopupMenuEx,
    WM_NULL,
};
use windows::core::{PCWSTR, Result};

#[derive(Clone, Debug, PartialEq, Eq)]
struct Line {
    label: String,
    number: Option<usize>,
    enabled: bool,
    checked: bool,
    inside: Vec<Line>,
}

fn lines(entries: &[Entry], actions: &mut Vec<MenuAction>) -> Vec<Line> {
    let mut line = |entry: &Entry| match entry {
        Entry::Separator => {
            Line { label: String::new(), number: None, enabled: false, checked: false, inside: Vec::new() }
        }
        Entry::Info(label) => {
            Line { label: escaped(label), number: None, enabled: false, checked: false, inside: Vec::new() }
        }
        Entry::Action { label, action, enabled, checked } => {
            actions.push(action.clone());
            Line {
                label: escaped(label),
                number: Some(actions.len()),
                enabled: *enabled,
                checked: *checked == Some(true),
                inside: Vec::new(),
            }
        }
        Entry::Submenu { label, entries } => Line {
            label: escaped(label),
            number: None,
            enabled: true,
            checked: false,
            inside: lines(entries, actions),
        },
    };
    entries.iter().map(&mut line).collect()
}

fn escaped(label: &str) -> String {
    label.replace('&', "&&")
}

fn build(lines: &[Line]) -> Result<HMENU> {
    let menu = unsafe { CreatePopupMenu()? };
    for line in lines {
        let text = wide(&line.label);
        let mut flags = if line.label.is_empty() { MF_SEPARATOR } else { MF_STRING };
        let state = |on: bool, flag: MENU_ITEM_FLAGS| if on { flag } else { MENU_ITEM_FLAGS(0) };
        flags |= state(!line.enabled, MF_GRAYED) | state(line.checked, MF_CHECKED);
        let mut number = line.number.unwrap_or(0);
        if !line.inside.is_empty() {
            flags |= MF_POPUP;
            number = build(&line.inside)?.0 as usize;
        }
        unsafe { AppendMenuW(menu, flags, number, PCWSTR(text.as_ptr()))? };
    }
    Ok(menu)
}

pub fn choose(window: HWND, entries: &[Entry]) -> Option<MenuAction> {
    let mut actions = Vec::new();
    let menu = build(&lines(entries, &mut actions)).ok()?;
    let mut place = Default::default();
    let how = (TPM_RETURNCMD | TPM_NONOTIFY | TPM_RIGHTBUTTON | TPM_BOTTOMALIGN).0;
    let number = unsafe {
        let _ = GetCursorPos(&mut place);
        let _ = SetForegroundWindow(window);
        let number = TrackPopupMenuEx(menu, how, place.x, place.y, window, None);
        let _ = PostMessageW(Some(window), WM_NULL, Default::default(), Default::default());
        let _ = DestroyMenu(menu);
        number.0
    };
    let index = usize::try_from(number).ok()?.checked_sub(1)?;
    actions.into_iter().nth(index)
}

pub fn icon(picture: &Picture) -> Result<HICON> {
    let side = i32::try_from(picture.side).unwrap_or_default();
    let colors: Vec<[u8; 4]> =
        picture.pixels.iter().map(|[red, green, blue, alpha]| [*blue, *green, *red, *alpha]).collect();
    let mask = vec![0_u8; picture.side.div_ceil(16) * 2 * picture.side];
    unsafe {
        let color = CreateBitmap(side, side, 1, 32, Some(colors.as_ptr().cast()));
        let mask = CreateBitmap(side, side, 1, 1, Some(mask.as_ptr().cast()));
        let parts = ICONINFO { fIcon: true.into(), hbmMask: mask, hbmColor: color, ..ICONINFO::default() };
        let icon = CreateIconIndirect(&parts);
        let _ = DeleteObject(color.into());
        let _ = DeleteObject(mask.into());
        icon
    }
}

#[cfg(test)]
mod tests {
    use super::{build, icon, lines};
    use crate::icon::paint;
    use tacito_engine::{Entry, Icon, MenuAction};
    use windows::Win32::UI::WindowsAndMessaging::{DestroyIcon, DestroyMenu, GetMenuItemCount};

    fn action(label: &str, checked: Option<bool>) -> Entry {
        Entry::Action { label: label.into(), action: MenuAction::Pause, enabled: true, checked }
    }

    #[test]
    fn every_action_of_the_menu_has_its_number() {
        let entries = [
            Entry::Info("Waiting for meetings".into()),
            Entry::Separator,
            Entry::Submenu { label: "Recent".into(), entries: vec![action("Q&A", Some(true))] },
            action("Pause", None),
        ];
        let mut actions = Vec::new();
        let lines = lines(&entries, &mut actions);
        assert_eq!(actions.len(), 2);
        assert!(!lines[0].enabled && lines[1].label.is_empty());
        assert_eq!((lines[2].inside[0].label.as_str(), lines[2].inside[0].number), ("Q&&A", Some(1)));
        assert!(lines[2].inside[0].checked && !lines[3].checked);
        assert_eq!(lines[3].number, Some(2));
        let menu = build(&lines).unwrap();
        unsafe {
            assert_eq!(GetMenuItemCount(Some(menu)), 4);
            DestroyMenu(menu).unwrap();
        }
    }

    #[test]
    fn the_icon_is_accepted_by_windows() {
        let icon = icon(&paint(Icon::Recording, 32, true)).unwrap();
        unsafe { DestroyIcon(icon).unwrap() };
    }
}
