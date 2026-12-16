use serde_json::{Value, json};
use std::collections::HashMap;
use std::io::{self, Write};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Mutex, PoisonError};
use tokio::sync::oneshot;

type Outcome = Result<Value, String>;

#[derive(Default)]
pub struct Link {
    last: AtomicU64,
    waiting: Mutex<HashMap<u64, oneshot::Sender<Outcome>>>,
}

impl Link {
    fn waiting(&self) -> std::sync::MutexGuard<'_, HashMap<u64, oneshot::Sender<Outcome>>> {
        self.waiting.lock().unwrap_or_else(PoisonError::into_inner)
    }

    fn write(id: u64, method: &str, params: &Value) -> io::Result<()> {
        let line = json!({"id": id, "method": method, "params": params});
        let mut output = io::stdout().lock();
        writeln!(output, "{line}")?;
        output.flush()
    }

    pub fn tell(&self, method: &str, params: &Value) {
        let id = self.last.fetch_add(1, Ordering::Relaxed) + 1;
        if let Err(error) = Link::write(id, method, params) {
            eprintln!("{method} was not delivered: {error}");
        }
    }

    pub async fn call(&self, method: &str, params: Value) -> Outcome {
        let id = self.last.fetch_add(1, Ordering::Relaxed) + 1;
        let (sender, receiver) = oneshot::channel();
        self.waiting().insert(id, sender);
        if let Err(error) = Link::write(id, method, &params) {
            self.waiting().remove(&id);
            return Err(error.to_string());
        }
        receiver.await.unwrap_or_else(|error| Err(error.to_string()))
    }

    pub fn answer(&self, id: u64, outcome: Outcome) {
        if let Some(sender) = self.waiting().remove(&id) {
            let _ = sender.send(outcome);
        }
    }
}
