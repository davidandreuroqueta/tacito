use std::collections::VecDeque;
use std::path::{Path, PathBuf};

#[derive(Debug, Default)]
pub struct ProcessingQueue {
    current: Option<PathBuf>,
    waiting: VecDeque<PathBuf>,
}

impl ProcessingQueue {
    pub fn current(&self) -> Option<&Path> {
        self.current.as_deref()
    }

    pub fn pending(&self) -> usize {
        self.waiting.len()
    }

    pub fn contains(&self, folder: &Path) -> bool {
        self.current() == Some(folder) || self.waiting.iter().any(|waiting| waiting == folder)
    }

    pub fn add(&mut self, folder: &Path) -> bool {
        let new = !self.contains(folder);
        if new {
            self.waiting.push_back(folder.to_path_buf());
        }
        new
    }

    pub fn start_next(&mut self) -> Option<PathBuf> {
        if self.current.is_some() {
            return None;
        }
        self.current = self.waiting.pop_front();
        self.current.clone()
    }

    pub fn finished(&mut self) {
        self.current = None;
    }
}

#[cfg(test)]
mod tests {
    use super::ProcessingQueue;
    use std::path::Path;

    #[test]
    fn meetings_are_processed_one_at_a_time_and_once() {
        let mut queue = ProcessingQueue::default();
        assert!(queue.add(Path::new("/a")) && queue.add(Path::new("/b")) && !queue.add(Path::new("/a")));
        assert_eq!(queue.start_next().as_deref(), Some(Path::new("/a")));
        assert!(!queue.add(Path::new("/a")) && queue.start_next().is_none());
        assert_eq!((queue.pending(), queue.contains(Path::new("/b"))), (1, true));
        queue.finished();
        assert_eq!(queue.start_next().as_deref(), Some(Path::new("/b")));
        queue.finished();
        assert!(queue.start_next().is_none() && queue.current().is_none());
    }
}
