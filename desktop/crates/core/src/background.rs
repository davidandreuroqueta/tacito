use std::path::{Path, PathBuf};
use std::time::{Duration, Instant};

pub const TRANSCRIPTION_INTERVAL: Duration = Duration::from_secs(60);
pub const PANEL_INTERVAL: Duration = Duration::from_secs(180);
pub const MIN_FREE_MEMORY_PCT: u64 = 25;

#[derive(Debug)]
pub struct Schedule {
    interval: Duration,
    last: Option<Instant>,
    in_progress: bool,
    folder: Option<PathBuf>,
}

impl Schedule {
    pub fn every(interval: Duration) -> Schedule {
        Schedule { interval, last: None, in_progress: false, folder: None }
    }

    pub fn is_due(&mut self, now: Instant, folder: &Path) -> bool {
        if self.folder.as_deref() != Some(folder) {
            self.folder = Some(folder.to_path_buf());
            self.last = Some(now);
            return false;
        }
        !self.in_progress && self.last.is_none_or(|last| now.duration_since(last) >= self.interval)
    }

    pub fn start(&mut self, now: Instant, free_memory: Option<u64>) -> bool {
        self.last = Some(now);
        self.in_progress = free_memory.is_some_and(|free| free >= MIN_FREE_MEMORY_PCT);
        self.in_progress
    }

    pub fn finished(&mut self, now: Instant) {
        self.in_progress = false;
        self.last = Some(now);
    }
}

#[cfg(test)]
mod tests {
    use super::{Schedule, TRANSCRIPTION_INTERVAL};
    use std::path::Path;
    use std::time::{Duration, Instant};

    #[test]
    fn background_work_waits_an_interval_and_never_overlaps() {
        let mut schedule = Schedule::every(TRANSCRIPTION_INTERVAL);
        let (start, folder) = (Instant::now(), Path::new("/m"));
        let later = |seconds| start + Duration::from_secs(seconds);
        assert!(!schedule.is_due(start, folder));
        assert!(!schedule.is_due(later(59), folder));
        assert!(schedule.is_due(later(60), folder));
        assert!(schedule.start(later(60), Some(40)));
        assert!(!schedule.is_due(later(200), folder));
        schedule.finished(later(200));
        assert!(!schedule.is_due(later(230), folder));
        assert!(schedule.is_due(later(260), folder));
    }

    #[test]
    fn little_free_memory_skips_the_turn() {
        let mut schedule = Schedule::every(TRANSCRIPTION_INTERVAL);
        let (start, folder) = (Instant::now(), Path::new("/m"));
        schedule.is_due(start, folder);
        assert!(!schedule.start(start, Some(10)));
        assert!(!schedule.start(start, None));
        assert!(schedule.is_due(start + TRANSCRIPTION_INTERVAL, folder));
        assert!(!schedule.is_due(start, Path::new("/other")));
    }
}
