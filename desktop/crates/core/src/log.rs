use chrono::Local;
use std::fs::{self, File, OpenOptions};
use std::io::Write;
use std::path::{Path, PathBuf};
use std::sync::Mutex;

const LARGEST: u64 = 5_000_000;
static LOG: Mutex<Option<LogFile>> = Mutex::new(None);

pub struct LogFile {
    path: PathBuf,
    largest: u64,
    file: Option<File>,
}

impl LogFile {
    pub fn new(path: &Path, largest: u64) -> LogFile {
        LogFile { path: path.to_path_buf(), largest, file: None }
    }

    pub fn append(&mut self, line: &str) {
        self.rotate_if_full();
        if self.file.is_none() {
            let _ = self.path.parent().map(fs::create_dir_all);
            self.file = OpenOptions::new().create(true).append(true).open(&self.path).ok();
        }
        if let Some(file) = &mut self.file {
            let _ = file.write_all(line.as_bytes());
        }
    }

    fn rotate_if_full(&mut self) {
        if fs::metadata(&self.path).map_or(0, |info| info.len()) < self.largest {
            return;
        }
        self.file = None;
        let mut rotated = self.path.clone().into_os_string();
        rotated.push(".1");
        let _ = fs::remove_file(&rotated);
        let _ = fs::rename(&self.path, rotated);
    }
}

pub fn open(path: &Path) {
    if let Ok(mut log) = LOG.lock() {
        *log = Some(LogFile::new(path, LARGEST));
    }
}

pub fn write(message: &str) {
    let Ok(mut log) = LOG.lock() else { return };
    if let Some(file) = log.as_mut() {
        let line = format!("{} {message}\n", Local::now().format("%Y-%m-%d %H:%M:%S"));
        file.append(&line);
        eprint!("{line}");
    }
}

#[macro_export]
macro_rules! log {
    ($($argument:tt)*) => { $crate::log::write(&format!($($argument)*)) };
}

#[cfg(test)]
mod tests {
    use super::{LogFile, open, write};
    use std::fs;

    #[test]
    fn a_full_log_is_rotated_once() {
        let folder = tempfile::tempdir().unwrap();
        let path = folder.path().join("logs").join("tacito.log");
        let mut log = LogFile::new(&path, 10);
        for line in ["first line\n", "second line\n", "third\n"] {
            log.append(line);
        }
        assert_eq!(fs::read_to_string(&path).unwrap(), "third\n");
        assert_eq!(
            fs::read_to_string(folder.path().join("logs").join("tacito.log.1")).unwrap(),
            "second line\n"
        );
    }

    #[test]
    fn messages_carry_the_time() {
        let folder = tempfile::tempdir().unwrap();
        let path = folder.path().join("tacito.log");
        write("before opening");
        open(&path);
        write("Tacito started");
        let text = fs::read_to_string(&path).unwrap();
        assert!(text.contains(" Tacito started\n") && !text.contains("before opening"));
    }
}
