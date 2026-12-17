use crate::engine::Engine;
use serde_json::{Value, json};
use std::path::{Path, PathBuf};
use std::time::Instant;
use tacito_core::background::{PANEL_INTERVAL, Schedule, TRANSCRIPTION_INTERVAL};
use tacito_core::commands;
use tacito_core::l10n::Phrase;
use tacito_core::log;
use tacito_core::process::Cancellation;

pub struct Background {
    transcription: Schedule,
    panel: Schedule,
    running: Cancellation,
}

#[derive(Clone, Copy)]
enum Job {
    Transcription,
    Panel,
}

impl Default for Background {
    fn default() -> Background {
        Background {
            transcription: Schedule::every(TRANSCRIPTION_INTERVAL),
            panel: Schedule::every(PANEL_INTERVAL),
            running: Cancellation::default(),
        }
    }
}

impl Background {
    pub fn started(folder: &Path, at: Instant) -> Background {
        let mut background = Background::default();
        background.transcription.is_due(at, folder);
        background.panel.is_due(at, folder);
        background
    }

    pub fn cancel(&mut self) {
        self.running.cancel();
        self.running = Cancellation::default();
    }

    fn schedule(&mut self, job: Job) -> &mut Schedule {
        match job {
            Job::Transcription => &mut self.transcription,
            Job::Panel => &mut self.panel,
        }
    }
}

impl Engine {
    pub fn transcribes_in_background(&self) -> bool {
        self.preferences.get().background_transcription.unwrap_or(self.config.live.background_transcription)
    }

    pub fn run_background(&mut self) {
        let recording = self.active.as_ref().filter(|active| active.capturing && !self.stopping());
        let Some(folder) = recording.map(|active| active.folder.clone()) else { return };
        if !self.transcribes_in_background() || self.pipeline_problem().is_some() {
            return;
        }
        for job in [Job::Transcription, Job::Panel] {
            if self.background.schedule(job).is_due(Instant::now(), &folder) {
                self.launch_background(job, &folder);
            }
        }
    }

    fn launch_background(&mut self, job: Job, folder: &Path) {
        let free = self.desktop.free_memory();
        if !self.background.schedule(job).start(Instant::now(), free) {
            log!("live: skipping the background work (free memory {free:?} %)");
            return;
        }
        let shown = folder.display().to_string();
        let command = match job {
            Job::Transcription => commands::live_transcription(&shown),
            Job::Panel => commands::live_panel(&shown),
        };
        let cancellation = self.background.running.clone();
        let folder = folder.to_path_buf();
        self.ask_pipeline(command, cancellation, move |engine, result| {
            engine.background.schedule(job).finished(Instant::now());
            engine.background_finished(job, &folder, result);
        });
    }

    fn background_finished(&mut self, job: Job, folder: &PathBuf, result: Result<Value, Phrase>) {
        let open = self.notebook.as_ref().is_some_and(|notebook| notebook.store.folder == *folder);
        if !open {
            return;
        }
        let mentions = result.as_ref().ok().and_then(|answer| answer.get("mentions")).cloned();
        let problem = match (job, &result) {
            (Job::Panel, Err(problem)) => Some(problem.text.clone()),
            _ => None,
        };
        let worked = result.is_ok();
        self.tell(
            "live",
            json!({"folder": folder, "mentions": mentions.unwrap_or_else(|| json!([])), "panel_error": problem}),
        );
        if worked {
            self.refresh_cards(folder);
            self.meeting_changed(folder);
        }
    }

    fn refresh_cards(&mut self, folder: &Path) {
        let command = commands::live_cards(&folder.display().to_string());
        let folder = folder.to_path_buf();
        self.ask_pipeline(command, self.background.running.clone(), move |engine, result| {
            if result.is_ok() {
                engine.meeting_changed(&folder);
            }
        });
    }
}
