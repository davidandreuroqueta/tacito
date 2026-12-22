use crate::engine::Engine;
use crate::meeting::{self, ClipRequest};
use crate::menu::{MenuAction, is_meeting_folder};
use crate::projects;
use serde_json::{Map, Value, json};
use std::fs;
use std::path::{Path, PathBuf};
use tacito_core::brief::Goal;
use tacito_core::commands::{self, Lane};
use tacito_core::l10n::Phrase;
use tacito_core::legacy::{self, Kind};
use tacito_core::process::Cancellation;
use tacito_core::{log, project_store};

type Answered = Result<Value, Phrase>;

struct Given<'a>(&'a Value);

impl<'a> Given<'a> {
    fn text(&self, key: &str) -> &'a str {
        self.0.get(key).and_then(Value::as_str).unwrap_or_default()
    }

    fn flag(&self, key: &str) -> Option<bool> {
        self.0.get(key).and_then(Value::as_bool)
    }

    fn index(&self) -> usize {
        let index = self.0.get("index").and_then(Value::as_u64).and_then(|index| usize::try_from(index).ok());
        index.unwrap_or(usize::MAX)
    }

    fn folder(&self) -> PathBuf {
        PathBuf::from(self.text("folder"))
    }
}

impl Engine {
    pub fn window_says(&mut self, request: &Value) {
        let method = request.get("method").and_then(Value::as_str).unwrap_or_default().to_owned();
        let parameters = request.get("params").cloned().unwrap_or_default();
        let id = request.get("id").cloned().unwrap_or_default();
        if self.later(&method, &parameters, id.clone()) {
            return;
        }
        let answered = self.now(&method, &Given(&parameters));
        self.reply(&id, answered);
    }

    fn reply(&mut self, id: &Value, answered: Answered) {
        if id.is_null() {
            return;
        }
        let message = match answered {
            Ok(value) => json!({"id": id, "ok": value}),
            Err(problem) => json!({"id": id, "error": problem.text}),
        };
        if !self.windows.is_empty() {
            self.desktop.send(message);
        }
    }

    fn later(&mut self, method: &str, parameters: &Value, id: Value) -> bool {
        if let Some(command) = commands::command(method, parameters) {
            let (method, parameters) = (method.to_owned(), parameters.clone());
            self.ask_pipeline(command, Cancellation::default(), move |engine, result| {
                engine.command_finished(&method, &parameters, &result);
                engine.reply(&id, result);
            });
            return true;
        }
        let answer = move |engine: &mut Engine, result: Answered| engine.reply(&id, result);
        match method {
            "meeting.read" => {
                let folder = Given(parameters).folder();
                self.work(
                    Lane::LiveRead,
                    move || meeting::read(&folder),
                    move |engine, read| answer(engine, Ok(read)),
                );
            }
            "clip.play" => match ClipRequest::read(parameters) {
                Some(clip) => self.play(clip, answer),
                None => answer(self, Err(Phrase::verbatim("clip"))),
            },
            "project.names" => {
                let folder = Given(parameters).folder();
                self.work(
                    Lane::LiveRead,
                    move || projects::names(&folder),
                    move |engine, names| answer(engine, Ok(names)),
                );
            }
            "project.choose" => {
                let project = parameters.get("project").and_then(Value::as_str).map(str::to_owned);
                self.choose_project(Given(parameters).folder(), move |_| Ok(project), answer);
            }
            "project.create" => {
                let name = Given(parameters).text("name").to_owned();
                let create = move |base: &Path| project_store::add(&name, base).map(Some);
                self.choose_project(Given(parameters).folder(), create, answer);
            }
            "calendar.add" => self.add_calendar(parameters, answer),
            "calendar.find" => self.find_calendars(parameters, answer),
            "pipeline.setup" => self.set_up_pipeline(answer),
            _ => return false,
        }
        true
    }

    fn command_finished(&mut self, method: &str, parameters: &Value, result: &Answered) {
        match method {
            "meeting.task" | "meeting.send" | "meeting.deliver" | "meeting.email" | "meeting.names"
            | "meeting.live" => {
                self.meeting_changed(&Given(parameters).folder());
            }
            "settings.set" | "settings.secret" if result.is_ok() => {
                self.reload_config();
                self.refresh_stale_calendars();
            }
            _ => {}
        }
        match method {
            "meeting.names" => self.refresh_recent(),
            "plugins.install" | "plugins.uninstall" | "plugins.enable" | "plugins.disable" => {
                self.tell("plugins", Value::Null);
            }
            _ => {}
        }
    }

    fn now(&mut self, method: &str, given: &Given) -> Answered {
        let (area, _) = method.split_once('.').unwrap_or_default();
        match area {
            "notes" => self.notes_call(method, given),
            "record" | "question" => Ok(self.record_call(method, given)),
            "window" => Ok(self.window_call(method, given)),
            "open" => self.open_call(method, given),
            _ => self.other_call(method, given),
        }
    }

    fn record_call(&mut self, method: &str, given: &Given) -> Value {
        match method {
            "record.start" => {
                let with_screen = given.flag("with_screen");
                if let Some(with_screen) = with_screen {
                    self.preferences.change(|preferences| preferences.with_screen = with_screen);
                }
                self.record_now(with_screen, "window");
            }
            "record.stop" => self.stop_by_hand(false),
            "record.discard" => self.stop_by_hand(true),
            "record.event" => self.change_event(given.index()),
            "question.ignore" => self.ignore(),
            "question.choose" => self.choose_event(given.index()),
            _ => unknown(method),
        }
        Value::Null
    }

    fn notes_call(&mut self, method: &str, given: &Given) -> Answered {
        match method {
            "notes.read" => {
                return Ok(self
                    .notebook
                    .as_ref()
                    .map(crate::notebook::Notebook::contents)
                    .unwrap_or_default());
            }
            "notes.write" => {
                let generation = given.0.get("generation").and_then(Value::as_u64).unwrap_or_default();
                return Ok(self.write_notes(generation, given.text("text")));
            }
            "notes.screenshot" => return self.save_screenshot(given.text("png")),
            "notes.capture" => return self.desktop.capture_region().map(|()| Value::Null),
            "notes.show" => self.show_notes(),
            "notes.new" => self.new_note(),
            "notes.edit" => self.edit_notes(&given.folder()),
            "notes.goals" => {
                let goals: Vec<Goal> = given
                    .0
                    .get("goals")
                    .cloned()
                    .and_then(|goals| serde_json::from_value(goals).ok())
                    .unwrap_or_default();
                self.save_goals(&given.folder(), goals);
            }
            _ => unknown(method),
        }
        Ok(Value::Null)
    }

    fn window_call(&mut self, method: &str, given: &Given) -> Value {
        match method {
            "window.ready" => {
                self.windows.insert(given.text("window").to_owned());
                return self.state();
            }
            "window.closed" => {
                let turn = given.0.get("turn").and_then(Value::as_u64).unwrap_or(u64::MAX);
                self.window_closed(given.text("window"), turn);
            }
            "window.show" => {
                let arguments = given.0.get("arguments").cloned().unwrap_or_else(|| json!({}));
                self.show(given.text("window"), arguments);
            }
            "window.moved" => {
                let place = given.0.get("place").cloned().unwrap_or_default();
                let name = given.text("window").to_owned();
                self.preferences.change(|preferences| {
                    preferences.windows.insert(name, place);
                });
            }
            _ => unknown(method),
        }
        Value::Null
    }

    fn window_closed(&mut self, name: &str, turn: u64) {
        if !self.desktop.window_closed(name, turn) {
            return;
        }
        self.windows.remove(name);
        match name {
            crate::engine::NOTES => self.hide_notebook(),
            crate::engine::MAIN | "voices" => self.recorder.stop_playback(),
            crate::engine::NOTICE => self.notice_closed(),
            _ => {}
        }
    }

    fn open_call(&mut self, method: &str, given: &Given) -> Answered {
        match method {
            "open.url" => {
                let url = given.text("url");
                if ["https://", "http://", "mailto:"].iter().any(|scheme| url.starts_with(scheme)) {
                    self.desktop.open(url)?;
                }
            }
            "open.folder" => self.desktop.reveal(&given.folder()),
            "open.plugins" => {
                let folder = self.folders.plugins();
                fs::create_dir_all(&folder).map_err(|error| Phrase::verbatim(error.to_string()))?;
                self.desktop.open(&folder.display().to_string())?;
            }
            "open.meetings" => {
                let folder = self.config.meetings_folder(&self.folders);
                self.desktop.open(&folder.display().to_string())?;
            }
            "open.meeting" => {
                let folder = given.folder();
                if is_meeting_folder(&folder) {
                    self.open_meeting(given.text("folder"));
                } else {
                    self.desktop.reveal(&folder);
                }
            }
            _ => unknown(method),
        }
        Ok(Value::Null)
    }

    fn other_call(&mut self, method: &str, given: &Given) -> Answered {
        match method {
            "recent.get" => return Ok(self.recent.clone()),
            "recent.refresh" => self.refresh_recent(),
            "clip.stop" => {
                self.recorder.stop_playback();
                self.tell("clip", json!({"key": null}));
            }
            "email.save" => return self.save_email(&given.folder(), given.text("text")),
            "voices.known" => return Ok(self.known_voices()),
            "calendar.remove" => self.remove_calendar(given.text("id")),
            "calendar.refresh" => self.refresh_calendars(),
            "preferences.set" => self.set_preferences(given.0),
            "notice.answer" => self.notified(given.text("id"), given.text("action")),
            "error.dismiss" => self.last_error.clear(),
            "app.menu" => self.menu_call(given),
            _ => unknown(method),
        }
        Ok(Value::Null)
    }

    fn menu_call(&mut self, given: &Given) {
        let action = match given.text("action") {
            "pause" => MenuAction::Pause,
            "pending" => MenuAction::TranscribePending,
            "configuration" => MenuAction::Configuration,
            "log" => MenuAction::Log,
            "login" => MenuAction::LoginItem,
            "quit" => MenuAction::Quit,
            other => {
                unknown(other);
                return;
            }
        };
        self.handle(crate::engine::Message::Menu(action));
    }

    fn set_preferences(&mut self, given: &Value) {
        let flag = |key: &str| given.get(key).and_then(Value::as_bool);
        let set = |target: &mut bool, key: &str| {
            if let Some(value) = flag(key) {
                *target = value;
            }
        };
        let background = flag("background_transcription");
        self.preferences.change(|preferences| {
            set(&mut preferences.with_screen, "with_screen");
            set(&mut preferences.open_notes, "open_notes");
            set(&mut preferences.show_live_transcript, "show_live_transcript");
            set(&mut preferences.assistant_open, "assistant_open");
            set(&mut preferences.hidden_when_sharing, "hidden_when_sharing");
            preferences.background_transcription = background.or(preferences.background_transcription);
        });
    }

    fn known_voices(&self) -> Value {
        let data = std::fs::read(self.folders.voice_library()).unwrap_or_default();
        let library = legacy::read(Kind::VoiceLibrary, &data).unwrap_or_default();
        let people = library.get("people").and_then(Value::as_object).cloned().unwrap_or_default();
        let counted: Map<String, Value> = people
            .into_iter()
            .map(|(name, samples)| (name, json!(samples.as_array().map_or(0, Vec::len))))
            .collect();
        Value::Object(counted)
    }
}

fn unknown(method: &str) {
    log!("window: unknown request {method}");
}
