use crate::l10n::Phrase;
use crate::{meeting_files, phrase};
use std::fs::{OpenOptions, TryLockError};
use std::path::Path;
use std::thread;
use std::time::{Duration, Instant};

pub const DEFAULT_WAIT: Duration = Duration::from_secs(10);
const POLL: Duration = Duration::from_millis(50);

pub fn holding<T>(
    folder: &Path,
    wait: Duration,
    body: impl FnOnce() -> Result<T, Phrase>,
) -> Result<T, Phrase> {
    let path = folder.join(meeting_files::LOCK);
    let unavailable = |error: &std::io::Error| {
        phrase!("I could not lock the meeting folder").followed_by(Phrase::verbatim(format!(" ({error})")))
    };
    let file = OpenOptions::new()
        .read(true)
        .write(true)
        .create(true)
        .truncate(false)
        .open(&path)
        .map_err(|error| unavailable(&error))?;
    let started = Instant::now();
    loop {
        match file.try_lock() {
            Ok(()) => break,
            Err(TryLockError::WouldBlock) if started.elapsed() < wait => thread::sleep(POLL),
            Err(TryLockError::WouldBlock) => {
                return Err(phrase!("The pipeline is still writing this meeting; try again in a moment"));
            }
            Err(TryLockError::Error(error)) => return Err(unavailable(&error)),
        }
    }
    let outcome = body();
    let _ = file.unlock();
    outcome
}

#[cfg(test)]
mod tests {
    use super::{DEFAULT_WAIT, holding};
    use crate::l10n::Phrase;
    use std::path::Path;
    use std::sync::mpsc;
    use std::thread;
    use std::time::Duration;

    #[test]
    fn the_body_runs_with_the_lock_and_releases_it() {
        let folder = tempfile::tempdir().unwrap();
        assert_eq!(holding(folder.path(), DEFAULT_WAIT, || Ok(1)), Ok(1));
        assert_eq!(holding(folder.path(), Duration::ZERO, || Ok(2)), Ok(2));
        let failed: Result<(), Phrase> = holding(folder.path(), DEFAULT_WAIT, || Err(Phrase::verbatim("no")));
        assert_eq!(failed, Err(Phrase::verbatim("no")));
    }

    #[test]
    fn a_busy_folder_is_reported_after_the_wait() {
        let folder = tempfile::tempdir().unwrap();
        let path = folder.path().to_path_buf();
        let (held, wait_held) = mpsc::channel();
        let (release, wait_release) = mpsc::channel::<()>();
        let holder = thread::spawn(move || {
            holding(&path, DEFAULT_WAIT, || {
                held.send(()).unwrap();
                wait_release.recv().unwrap();
                Ok(())
            })
        });
        wait_held.recv().unwrap();
        assert!(holding(folder.path(), Duration::from_millis(60), || Ok(())).is_err());
        release.send(()).unwrap();
        assert!(holder.join().unwrap().is_ok());
    }

    #[test]
    fn a_missing_folder_cannot_be_locked() {
        assert!(holding(Path::new("/missing/folder"), Duration::ZERO, || Ok(())).is_err());
    }
}
