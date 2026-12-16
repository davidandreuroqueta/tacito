use super::Notify;
use crate::{MicrophoneUser, Notice};
use std::collections::BTreeSet;
use tacito_core::{log, processes};
use windows::Win32::Foundation::{CloseHandle, ERROR_SUCCESS};
use windows::Win32::System::Registry::{
    HKEY, REG_NOTIFY_CHANGE_LAST_SET, REG_NOTIFY_CHANGE_NAME, RegNotifyChangeKeyValue,
};
use windows::Win32::System::Threading::{CreateEventW, INFINITE, WaitForSingleObject};
use windows_registry::{CURRENT_USER, Key};

const PLACE: &str =
    r"Software\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\microphone";
const DESKTOP_PROGRAMS: &str = "NonPackaged";
const STARTED: &str = "LastUsedTimeStart";
const STOPPED: &str = "LastUsedTimeStop";

pub fn watch(notify: &Notify) {
    if let Err(error) = follow(notify) {
        log!("sound: the programs that use the microphone cannot be watched: {error}");
    }
}

fn follow(notify: &Notify) -> windows::core::Result<()> {
    let key = CURRENT_USER.options().read().create().write().open(PLACE)?;
    let changed = unsafe { CreateEventW(None, false, false, None)? };
    let mut known = Vec::new();
    loop {
        let what = REG_NOTIFY_CHANGE_NAME | REG_NOTIFY_CHANGE_LAST_SET;
        let asked =
            unsafe { RegNotifyChangeKeyValue(HKEY(key.as_raw().cast()), true, what, Some(changed), true) };
        if asked != ERROR_SUCCESS {
            let _ = unsafe { CloseHandle(changed) };
            return asked.ok();
        }
        let users = users(&key);
        if users != known {
            known.clone_from(&users);
            notify(Notice::MicrophoneUsers(users));
        }
        unsafe { WaitForSingleObject(changed, INFINITE) };
    }
}

fn users(key: &Key) -> Vec<MicrophoneUser> {
    let running: BTreeSet<String> =
        processes::running().into_iter().map(|process| process.name.to_lowercase()).collect();
    let own = std::env::current_exe().ok();
    let own = own.as_deref().and_then(|program| program.file_name()).unwrap_or_default().to_os_string();
    let desktop = key.open(DESKTOP_PROGRAMS).map(|programs| listening(&programs)).unwrap_or_default();
    let programs = desktop
        .iter()
        .map(|path| program(path))
        .filter(|name| running.contains(&name.to_lowercase()) && !own.eq_ignore_ascii_case(name));
    let packaged = listening(key).into_iter().filter(|name| name != DESKTOP_PROGRAMS);
    let names: BTreeSet<String> = programs.map(str::to_owned).chain(packaged).collect();
    names.into_iter().map(|name| MicrophoneUser { programs: vec![name], process: None }).collect()
}

fn listening(key: &Key) -> Vec<String> {
    let Ok(names) = key.keys() else { return Vec::new() };
    let time = |name: &str, value: &str| key.open(name).and_then(|entry| entry.get_u64(value)).ok();
    names.filter(|name| is_listening(time(name, STARTED), time(name, STOPPED))).collect()
}

fn is_listening(started: Option<u64>, stopped: Option<u64>) -> bool {
    started.is_some_and(|time| time > 0) && stopped == Some(0)
}

fn program(entry: &str) -> &str {
    entry.rsplit('#').next().unwrap_or(entry)
}

#[cfg(test)]
mod tests {
    use super::{DESKTOP_PROGRAMS, is_listening, listening, program, users};
    use windows_registry::CURRENT_USER;

    #[test]
    fn a_program_listens_from_its_start_to_its_stop() {
        assert!(is_listening(Some(5), Some(0)));
        assert!(!is_listening(Some(5), Some(9)));
        assert!(
            !is_listening(None, Some(0)) && !is_listening(Some(0), Some(0)) && !is_listening(Some(5), None)
        );
        assert_eq!(program("C:#Users#sam#AppData#Roaming#Zoom#bin#Zoom.exe"), "Zoom.exe");
    }

    #[test]
    fn the_registry_tells_which_programs_listen() {
        let place = format!(r"Software\TacitoTests\{}", std::process::id());
        let key = CURRENT_USER.create(&place).unwrap();
        let write = |name: &str, started: u64, stopped: u64| {
            let entry = key.create(name).unwrap();
            entry.set_u64("LastUsedTimeStart", started).unwrap();
            entry.set_u64("LastUsedTimeStop", stopped).unwrap();
        };
        write("MSTeams_8wekyb3d8bbwe", 7, 0);
        write("Recorder_8wekyb3d8bbwe", 7, 8);
        write(&format!(r"{DESKTOP_PROGRAMS}\C:#Gone#not-running.exe"), 7, 0);
        assert_eq!(listening(&key), ["MSTeams_8wekyb3d8bbwe"]);
        let found: Vec<_> = users(&key).into_iter().flat_map(|user| user.programs).collect();
        assert_eq!(found, ["MSTeams_8wekyb3d8bbwe"]);
        CURRENT_USER.remove_tree(&place).unwrap();
    }
}
