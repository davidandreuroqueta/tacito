use crate::engine::{Engine, Message};
use std::collections::{HashMap, VecDeque};
use std::sync::mpsc::Sender;
use std::sync::{Arc, Mutex, MutexGuard, PoisonError};
use std::thread;
use tacito_core::commands::Lane;
use tacito_core::log;

type Job = Box<dyn FnOnce() + Send>;

#[derive(Default)]
struct LaneState {
    waiting: VecDeque<Job>,
    running: bool,
}

pub struct Workers {
    results: Sender<Message>,
    lanes: HashMap<Lane, Arc<Mutex<LaneState>>>,
}

impl Workers {
    pub fn new(results: Sender<Message>) -> Workers {
        Workers { results, lanes: HashMap::new() }
    }

    pub fn start<T: Send + 'static>(
        &mut self,
        lane: Lane,
        work: impl FnOnce() -> T + Send + 'static,
        then: impl FnOnce(&mut Engine, T) + Send + 'static,
    ) {
        let results = self.results.clone();
        let job: Job = Box::new(move || {
            let result = work();
            let _ = results.send(Message::Done(Box::new(move |engine| then(engine, result))));
        });
        if lane == Lane::Ask {
            launch(job);
            return;
        }
        let state = Arc::clone(self.lanes.entry(lane).or_default());
        let mut guard = locked(&state);
        guard.waiting.push_back(job);
        if !guard.running {
            guard.running = true;
            let shared = Arc::clone(&state);
            launch(Box::new(move || drain(&shared)));
        }
    }
}

fn locked(state: &Mutex<LaneState>) -> MutexGuard<'_, LaneState> {
    state.lock().unwrap_or_else(PoisonError::into_inner)
}

fn launch(job: Job) {
    if let Err(error) = thread::Builder::new().name("work".into()).spawn(job) {
        log!("work: the thread does not start: {error}");
    }
}

fn drain(state: &Mutex<LaneState>) {
    loop {
        let next = {
            let mut guard = locked(state);
            let next = guard.waiting.pop_front();
            guard.running = next.is_some();
            next
        };
        match next {
            Some(job) => job(),
            None => return,
        }
    }
}
