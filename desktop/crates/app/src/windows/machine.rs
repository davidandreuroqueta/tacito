use super::shapes::wide;
use std::collections::BTreeSet;
use std::os::windows::process::CommandExt;
use std::path::Path;
use std::process::Command;
use tacito_core::l10n::Phrase;
use tacito_core::{log, phrase, processes};
use windows::Win32::System::SystemInformation::{GlobalMemoryStatusEx, MEMORYSTATUSEX};
use windows::Win32::UI::Shell::ShellExecuteW;
use windows::Win32::UI::WindowsAndMessaging::SW_SHOWNORMAL;
use windows::core::{PCWSTR, w};

const SMALLEST_SUCCESS: isize = 33;

pub fn open(target: &str) -> Result<(), Phrase> {
    let file = wide(target);
    let answer = unsafe { ShellExecuteW(None, w!("open"), PCWSTR(file.as_ptr()), None, None, SW_SHOWNORMAL) };
    if answer.0 as isize >= SMALLEST_SUCCESS {
        return Ok(());
    }
    Err(phrase!("Windows could not open %@", target))
}

pub fn reveal(path: &Path) {
    let chosen = format!("/select,\"{}\"", path.display());
    if let Err(error) = Command::new("explorer.exe").raw_arg(chosen).spawn() {
        log!("open: {error}");
    }
}

pub fn running_programs() -> BTreeSet<String> {
    processes::running().into_iter().map(|process| process.name).collect()
}

pub fn free_memory() -> Option<u64> {
    let size = u32::try_from(size_of::<MEMORYSTATUSEX>()).ok()?;
    let mut status = MEMORYSTATUSEX { dwLength: size, ..MEMORYSTATUSEX::default() };
    unsafe { GlobalMemoryStatusEx(&mut status) }.ok()?;
    Some(100 - u64::from(status.dwMemoryLoad.min(100)))
}

#[cfg(test)]
mod tests {
    use super::{free_memory, open, running_programs};

    #[test]
    fn the_state_of_the_computer_is_read() {
        assert!(free_memory().is_some_and(|free| free <= 100));
        assert!(running_programs().iter().any(|name| name.ends_with(".exe")));
    }

    #[test]
    fn a_file_that_does_not_exist_is_explained() {
        let failure = open(r"C:\tacito-tests\missing.txt").unwrap_err();
        assert!(failure.english.ends_with("missing.txt"));
    }
}
