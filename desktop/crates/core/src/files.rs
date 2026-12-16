use std::fs::{self, File};
use std::io::{self, Write};
use std::path::{Path, PathBuf};
use std::process;
use std::sync::atomic::{AtomicU64, Ordering};

static STAGED: AtomicU64 = AtomicU64::new(0);

pub fn write_atomic(path: &Path, data: &[u8]) -> io::Result<()> {
    let staging = staging_path(path);
    let written = File::create(&staging).and_then(|mut file| {
        file.write_all(data)?;
        file.sync_data()
    });
    let moved = written.and_then(|()| fs::rename(&staging, path));
    if moved.is_err() {
        let _ = fs::remove_file(&staging);
    }
    moved
}

fn staging_path(path: &Path) -> PathBuf {
    let count = STAGED.fetch_add(1, Ordering::Relaxed);
    let mut name = path.file_name().unwrap_or_default().to_os_string();
    name.push(format!(".{}{count:03}.tmp", process::id()));
    path.with_file_name(name)
}

pub fn create_private_folder(path: &Path) -> io::Result<()> {
    let mut builder = fs::DirBuilder::new();
    builder.recursive(true);
    #[cfg(unix)]
    std::os::unix::fs::DirBuilderExt::mode(&mut builder, 0o700);
    builder.create(path)
}

pub fn names_in(folder: &Path) -> Vec<String> {
    let entries = fs::read_dir(folder).into_iter().flatten().flatten();
    let mut names: Vec<String> = entries.filter_map(|entry| entry.file_name().into_string().ok()).collect();
    names.sort();
    names
}

pub fn name_of(folder: &Path) -> String {
    folder.file_name().unwrap_or_default().to_string_lossy().into_owned()
}

#[cfg(test)]
mod tests {
    use super::{create_private_folder, name_of, names_in, write_atomic};
    use std::fs;
    use std::path::Path;

    #[test]
    fn an_atomic_write_replaces_the_file_and_leaves_no_staging_file() {
        let folder = tempfile::tempdir().unwrap();
        let path = folder.path().join("meta.json");
        write_atomic(&path, b"one").unwrap();
        write_atomic(&path, b"two").unwrap();
        assert_eq!(fs::read(&path).unwrap(), b"two");
        assert_eq!(names_in(folder.path()), ["meta.json"]);
    }

    #[test]
    fn a_failed_write_reports_the_error() {
        let folder = tempfile::tempdir().unwrap();
        assert!(write_atomic(&folder.path().join("missing").join("x"), b"").is_err());
    }

    #[test]
    fn a_meeting_folder_is_created_with_its_parents() {
        let root = tempfile::tempdir().unwrap();
        let folder = root.path().join("a").join("b");
        create_private_folder(&folder).unwrap();
        assert!(folder.is_dir());
        assert_eq!(name_of(&folder), "b");
        assert_eq!(name_of(Path::new("/")), "");
    }
}
