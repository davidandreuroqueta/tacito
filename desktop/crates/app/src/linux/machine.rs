use std::collections::BTreeSet;
use std::fs;
use std::path::Path;
use std::process::{Command, Stdio};
use std::thread;
use tacito_core::l10n::Phrase;
use tacito_core::{log, phrase};
use zbus::blocking::Connection;

const FILE_MANAGER: &str = "org.freedesktop.FileManager1";
const IMAGE_VARIABLES: [&str; 6] = [
    "LD_LIBRARY_PATH",
    "GDK_PIXBUF_MODULE_FILE",
    "GIO_MODULE_DIR",
    "GTK_PATH",
    "GTK_EXE_PREFIX",
    "XDG_DATA_DIRS",
];

pub fn open(target: &str) -> Result<(), Phrase> {
    let mut command = Command::new("xdg-open");
    command.arg(target).stdin(Stdio::null()).stdout(Stdio::null()).stderr(Stdio::null());
    if std::env::var_os("APPIMAGE").is_some() {
        for name in IMAGE_VARIABLES {
            command.env_remove(name);
        }
    }
    let mut opening =
        command.spawn().map_err(|error| phrase!("xdg-open does not start: %@", error.to_string()))?;
    thread::spawn(move || match opening.wait() {
        Ok(status) if status.success() => {}
        Ok(status) => log!("open: xdg-open ended with {status}"),
        Err(error) => log!("open: {error}"),
    });
    Ok(())
}

pub fn reveal(connection: Option<&Connection>, path: &Path) {
    let address = format!("file://{}", encoded(&path.display().to_string()));
    let shown = connection.is_some_and(|connection| {
        let arguments = (vec![address], "");
        let place = "/org/freedesktop/FileManager1";
        connection.call_method(Some(FILE_MANAGER), place, Some(FILE_MANAGER), "ShowItems", &arguments).is_ok()
    });
    if !shown && let Err(problem) = open(&path.display().to_string()) {
        log!("open: {}", problem.english);
    }
}

fn encoded(path: &str) -> String {
    path.bytes()
        .map(|byte| match byte {
            b'/' | b'-' | b'.' | b'_' | b'~' => char::from(byte).to_string(),
            byte if byte.is_ascii_alphanumeric() => char::from(byte).to_string(),
            byte => format!("%{byte:02X}"),
        })
        .collect()
}

pub fn program_of(process: u32) -> Vec<String> {
    let folder = Path::new("/proc").join(process.to_string());
    let short = fs::read_to_string(folder.join("comm")).map(|name| name.trim().to_owned());
    let long = fs::read_link(folder.join("exe"))
        .map(|path| path.file_name().unwrap_or_default().to_string_lossy().into_owned());
    [short, long].into_iter().flatten().filter(|name| !name.is_empty()).collect()
}

pub fn running_programs() -> BTreeSet<String> {
    let Ok(entries) = fs::read_dir("/proc") else { return BTreeSet::new() };
    entries
        .flatten()
        .filter_map(|entry| entry.file_name().to_str()?.parse().ok())
        .flat_map(program_of)
        .collect()
}

pub fn free_memory() -> Option<u64> {
    free_percentage(&fs::read_to_string("/proc/meminfo").ok()?)
}

fn free_percentage(text: &str) -> Option<u64> {
    let value = |name: &str| {
        let line = text.lines().find_map(|line| line.strip_prefix(name)?.strip_prefix(':'))?;
        line.split_whitespace().next()?.parse::<u64>().ok()
    };
    (value("MemAvailable")? * 100).checked_div(value("MemTotal")?)
}

#[cfg(test)]
mod tests {
    use super::{encoded, free_memory, free_percentage, program_of, running_programs};

    #[test]
    fn the_free_memory_is_a_percentage() {
        let text = "MemTotal:       16000000 kB\nMemFree: 1 kB\nMemAvailable:    4000000 kB\n";
        assert_eq!(free_percentage(text), Some(25));
        assert_eq!(free_percentage("MemTotal: 0 kB\nMemAvailable: 1 kB"), None);
        assert!(free_memory().is_some_and(|free| free <= 100));
    }

    #[test]
    fn this_process_is_among_the_running_programs() {
        let own = program_of(std::process::id());
        assert!(!own.is_empty() && own.iter().all(|name| running_programs().contains(name)));
    }

    #[test]
    fn a_path_becomes_an_address() {
        assert_eq!(encoded("/home/sam/Reunión 1"), "/home/sam/Reuni%C3%B3n%201");
    }
}
