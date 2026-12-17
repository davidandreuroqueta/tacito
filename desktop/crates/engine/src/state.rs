use crate::engine::Engine;
use crate::menu;
use crate::question;
use serde_json::{Value, json};
use tacito_core::detection::Phase;
use tacito_core::events;
use tacito_core::l10n;
use tacito_core::platform::{CURRENT, System};

impl Engine {
    fn phase_name(&self) -> &'static str {
        if self.active.is_some() {
            "recording"
        } else if self.machine.phase == Phase::Asking {
            "asking"
        } else if self.queue.current().is_some() {
            "transcribing"
        } else if self.paused_until.is_some() {
            "paused"
        } else {
            "listening"
        }
    }

    fn active_json(&self) -> Value {
        let Some(active) = &self.active else { return Value::Null };
        let events = self.recording_events();
        let (me, others) = self.recorder.levels();
        json!({
            "folder": active.folder,
            "title": active.title,
            "app": self.machine.app,
            "seconds": active.seconds().floor(),
            "capturing": active.capturing,
            "stopping": self.stopping(),
            "with_screen": active.with_screen,
            "levels": {"me": rounded(me), "others": rounded(others)},
            "ends_in": menu::remaining(self),
            "choices": question::choices(&events),
            "chosen": question::position(&events, self.machine.recording_event.as_ref()),
        })
    }

    pub fn state(&self) -> Value {
        let preferences = self.preferences.get();
        let facts = self.desktop.facts();
        let upcoming: Vec<Value> = self
            .agenda
            .upcoming(&self.config.ignored_calendars)
            .into_iter()
            .map(events::Event::json)
            .collect();
        json!({
            "language": l10n::language().code(),
            "system": if CURRENT == System::Windows { "windows" } else { "linux" },
            "version": self.version,
            "phase": self.phase_name(),
            "app": self.machine.app,
            "recording": self.active_json(),
            "question": self.question.json(),
            "can_record": self.can_record(),
            "pending": self.queue.pending(),
            "processing": self.queue.current(),
            "paused_until": self.paused_until.map(events::time),
            "error": self.last_error,
            "incident": self.last_incident,
            "me": self.config.me,
            "meetings_folder": self.config.meetings_folder(&self.folders),
            "plugins_folder": self.folders.shortened(&self.folders.plugins()),
            "python": self.config.python,
            "pipeline_ready": self.pipeline_problem().is_none(),
            "setting_up": self.setup.is_some(),
            "checks": self.checks(),
            "upcoming": upcoming,
            "calendars": self.calendars_json(),
            "uses_calendar": self.config.use_calendar,
            "notebook": self.notebook.as_ref().map(|notebook| {
                notebook.json(self.briefs.is_running(&notebook.store.folder))
            }),
            "shortcut": facts.shortcut_label,
            "login_item": facts.login_item,
            "preferences": {
                "with_screen": preferences.with_screen,
                "open_notes": preferences.open_notes,
                "background_transcription": self.transcribes_in_background(),
                "show_live_transcript": preferences.show_live_transcript,
                "assistant_open": preferences.assistant_open,
                "hidden_when_sharing": preferences.hidden_when_sharing,
            },
        })
    }
}

fn rounded(level: f32) -> f64 {
    (f64::from(level) * 100.0).round() / 100.0
}
