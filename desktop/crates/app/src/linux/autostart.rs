use std::env;
use std::fs;
use std::path::{Path, PathBuf};
use tacito_core::files;
use tacito_core::l10n::Phrase;

fn file() -> PathBuf {
    let absolute = |name: &str| env::var_os(name).map(PathBuf::from).filter(|path| path.is_absolute());
    let config = absolute("XDG_CONFIG_HOME")
        .or_else(|| absolute("HOME").map(|home| home.join(".config")))
        .unwrap_or_default();
    config.join("autostart").join("tacito.desktop")
}

fn program() -> PathBuf {
    let image = env::var_os("APPIMAGE").map(PathBuf::from);
    image.or_else(|| env::current_exe().ok()).unwrap_or_else(|| "tacito".into())
}

fn entry(program: &Path) -> String {
    let quoted: String = program
        .display()
        .to_string()
        .chars()
        .flat_map(|letter| {
            let special = matches!(letter, '"' | '`' | '$' | '\\');
            special.then_some("\\\\").into_iter().flat_map(str::chars).chain([letter])
        })
        .collect::<String>()
        .replace('%', "%%");
    format!(
        "[Desktop Entry]\nType=Application\nName=Tácito\nExec=\"{quoted}\" --background\nIcon=tacito\nTerminal=false\nX-GNOME-Autostart-enabled=true\n"
    )
}

pub fn login_item() -> Option<bool> {
    let text = fs::read_to_string(file()).unwrap_or_default();
    Some(is_enabled(&text))
}

fn is_enabled(text: &str) -> bool {
    let set = |line: &str| text.lines().any(|found| found.trim() == line);
    !text.is_empty() && !set("Hidden=true") && !set("X-GNOME-Autostart-enabled=false")
}

pub fn set_login_item(enabled: bool) -> Result<(), Phrase> {
    let file = file();
    let changed = if enabled {
        let folder = file.parent().map_or(Ok(()), fs::create_dir_all);
        folder.and_then(|()| files::write_atomic(&file, entry(&program()).as_bytes()))
    } else {
        fs::remove_file(&file)
    };
    changed.map_err(|error| Phrase::verbatim(error.to_string()))
}

#[cfg(test)]
mod tests {
    use super::{entry, is_enabled};
    use std::path::Path;

    #[test]
    fn the_entry_starts_the_app_in_the_background() {
        let text = entry(Path::new("/opt/My Apps/100%/tacito"));
        assert!(text.contains("Exec=\"/opt/My Apps/100%%/tacito\" --background\n"));
        assert!(is_enabled(&text));
        assert!(!is_enabled(""));
        assert!(!is_enabled(&text.replace("enabled=true", "enabled=false")));
        assert!(!is_enabled(&format!("{text}Hidden=true\n")));
    }
}
