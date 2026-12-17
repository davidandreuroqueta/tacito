use std::env;
use std::path::{Path, PathBuf};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum System {
    Linux,
    Windows,
}

pub const CURRENT: System = if cfg!(windows) { System::Windows } else { System::Linux };

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Folders {
    pub config: PathBuf,
    pub data: PathBuf,
    pub home: PathBuf,
}

impl Folders {
    pub fn current() -> Folders {
        Folders::of(CURRENT, &|name| env::var(name).ok())
    }

    pub fn of(system: System, variable: &dyn Fn(&str) -> Option<String>) -> Folders {
        let absolute = |name: &str| variable(name).map(PathBuf::from).filter(|path| path.is_absolute());
        match system {
            System::Linux => {
                let home = absolute("HOME").unwrap_or_else(|| PathBuf::from("/"));
                let config = absolute("XDG_CONFIG_HOME").unwrap_or_else(|| home.join(".config"));
                let data = absolute("XDG_DATA_HOME").unwrap_or_else(|| home.join(".local/share"));
                Folders { config: config.join("tacito"), data: data.join("tacito"), home }
            }
            System::Windows => {
                let home = absolute("USERPROFILE").unwrap_or_else(|| PathBuf::from("C:\\"));
                let config = absolute("APPDATA").unwrap_or_else(|| home.join("AppData").join("Roaming"));
                let data = absolute("LOCALAPPDATA").unwrap_or_else(|| home.join("AppData").join("Local"));
                Folders { config: config.join("Tacito"), data: data.join("Tacito"), home }
            }
        }
    }

    pub fn config_file(&self) -> PathBuf {
        env::var_os("TACITO_CONFIG").map_or_else(|| self.config.join("config.json"), PathBuf::from)
    }

    pub fn log_file(&self) -> PathBuf {
        self.data.join("logs").join("tacito.log")
    }

    pub fn preferences_file(&self) -> PathBuf {
        self.data.join("preferences.json")
    }

    pub fn agenda_file(&self) -> PathBuf {
        self.config.join("today-agenda.json")
    }

    pub fn voice_library(&self) -> PathBuf {
        self.config.join("voices.json")
    }

    pub fn plugins(&self) -> PathBuf {
        self.config.join("plugins")
    }

    pub fn shortened(&self, path: &Path) -> String {
        match path.strip_prefix(&self.home) {
            Ok(rest) => Path::new("~").join(rest).display().to_string(),
            Err(_) => path.display().to_string(),
        }
    }

    pub fn expand(&self, path: &str) -> PathBuf {
        let path = path.trim();
        match path.strip_prefix('~') {
            Some("") => self.home.clone(),
            Some(rest) if rest.starts_with(['/', '\\']) => self.home.join(&rest[1..]),
            _ => PathBuf::from(path),
        }
    }
}

const INSTALLERS: [&str; 3] = [".cargo/bin", "AppData/Local/Microsoft/WinGet/Links", "/snap/bin"];

pub fn search_path(home: &Path, inherited: Option<&str>) -> String {
    let separator = if cfg!(windows) { ";" } else { ":" };
    let local = home.join(".local").join("bin");
    match inherited.filter(|path| !path.is_empty()) {
        Some(path) => format!("{}{separator}{path}", local.display()),
        None => local.display().to_string(),
    }
}

pub fn find_program(name: &str, home: &Path) -> Option<PathBuf> {
    let file = format!("{name}{}", env::consts::EXE_SUFFIX);
    let path = search_path(home, env::var("PATH").ok().as_deref());
    let installers = INSTALLERS.map(|folder| home.join(folder));
    env::split_paths(&path).chain(installers).map(|folder| folder.join(&file)).find(|path| path.is_file())
}

pub fn resources() -> Option<PathBuf> {
    if let Some(folder) = env::var_os("TACITO_RESOURCES") {
        return Some(PathBuf::from(folder));
    }
    let program = env::current_exe().ok()?;
    let folder = program.parent()?;
    let installed = folder.parent().map(|prefix| prefix.join("lib").join("tacito"));
    [installed, Some(folder.join("resources")), Some(folder.to_path_buf())]
        .into_iter()
        .flatten()
        .find(|candidate| candidate.join("pipeline").is_dir())
}

#[cfg(test)]
mod tests {
    use super::{Folders, System};
    use std::path::Path;

    #[test]
    fn windows_folders_use_the_names_the_pipeline_uses() {
        let folders = Folders::of(System::Windows, &|_| None);
        assert!(folders.config.ends_with(Path::new("AppData").join("Roaming").join("Tacito")));
        assert!(folders.data.ends_with(Path::new("AppData").join("Local").join("Tacito")));
    }
}

#[cfg(all(test, unix))]
mod unix_tests {
    use super::{Folders, System, search_path};
    use std::path::{Path, PathBuf};

    fn linux(pairs: &[(&str, &str)]) -> Folders {
        Folders::of(System::Linux, &|name| {
            pairs.iter().find(|(key, _)| *key == name).map(|(_, value)| (*value).to_owned())
        })
    }

    #[test]
    fn linux_folders_follow_the_xdg_variables_when_they_are_absolute() {
        let plain = linux(&[("HOME", "/home/sam"), ("XDG_CONFIG_HOME", "relative")]);
        assert_eq!(plain.config, PathBuf::from("/home/sam/.config/tacito"));
        assert_eq!(plain.data, PathBuf::from("/home/sam/.local/share/tacito"));
        let moved = linux(&[("HOME", "/home/sam"), ("XDG_CONFIG_HOME", "/conf"), ("XDG_DATA_HOME", "/data")]);
        assert_eq!(moved.config, PathBuf::from("/conf/tacito"));
        assert_eq!(moved.log_file(), PathBuf::from("/data/tacito/logs/tacito.log"));
        assert_eq!(moved.preferences_file(), PathBuf::from("/data/tacito/preferences.json"));
        assert_eq!(moved.voice_library(), PathBuf::from("/conf/tacito/voices.json"));
    }

    #[test]
    fn a_leading_tilde_is_the_home_folder() {
        let folders = linux(&[("HOME", "/home/sam")]);
        assert_eq!(folders.expand("~/Documents/Tacito"), PathBuf::from("/home/sam/Documents/Tacito"));
        assert_eq!(folders.expand("~"), PathBuf::from("/home/sam"));
        assert_eq!(folders.expand(" /srv/meetings "), PathBuf::from("/srv/meetings"));
        assert_eq!(folders.expand("~other/x"), PathBuf::from("~other/x"));
    }

    #[test]
    fn the_local_programs_folder_goes_first_in_the_path() {
        assert_eq!(search_path(Path::new("/home/sam"), Some("/usr/bin")), "/home/sam/.local/bin:/usr/bin");
        assert_eq!(search_path(Path::new("/home/sam"), None), "/home/sam/.local/bin");
    }
}
