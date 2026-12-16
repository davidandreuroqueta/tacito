use std::path::{Path, PathBuf};
use std::{fs, io};

const FORMATS: [&str; 3] = ["png", "jpg", "jpeg"];

fn inside(folder: &str, path: &str) -> Option<PathBuf> {
    let (below, name) = path.split_once('/')?;
    let plain =
        !below.is_empty() && below.chars().all(|letter| letter.is_alphanumeric() || "_-".contains(letter));
    let picture = !name.contains(['/', '\\'])
        && Path::new(name)
            .extension()
            .and_then(|format| format.to_str())
            .is_some_and(|format| FORMATS.contains(&format.to_lowercase().as_str()));
    (plain && picture && Path::new(folder).is_absolute()).then(|| Path::new(folder).join(below).join(name))
}

pub fn read(folder: &str, path: &str) -> io::Result<Vec<u8>> {
    let file = inside(folder, path).ok_or(io::ErrorKind::InvalidInput)?;
    if !fs::symlink_metadata(&file)?.is_file() {
        return Err(io::ErrorKind::InvalidInput.into());
    }
    fs::read(file)
}

#[cfg(test)]
mod tests {
    use super::read;
    use std::fs;

    #[test]
    fn only_the_pictures_of_a_meeting_are_read() {
        let home = std::env::temp_dir().join(format!("tacito-picture-{}", std::process::id()));
        let shots = home.join("screenshots");
        fs::create_dir_all(&shots).expect("the folder can be created");
        fs::write(shots.join("1 a.PNG"), b"picture").expect("the picture can be written");
        fs::write(home.join("notes.md"), b"notes").expect("the notes can be written");
        let folder = home.to_str().expect("the path is text");
        assert_eq!(read(folder, "screenshots/1 a.PNG").ok(), Some(b"picture".to_vec()));
        let refused =
            ["notes.md", "../x.png", "screenshots/../notes.png", "screenshots/no.png", "screenshots/a.md"];
        for path in refused {
            assert!(read(folder, path).is_err(), "{path}");
        }
        assert!(read("relative", "screenshots/1 a.PNG").is_err());
        fs::remove_dir_all(home).expect("the folder can be removed");
    }
}
