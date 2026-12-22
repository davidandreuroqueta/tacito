use crate::engine::{Engine, NOTES};
use chrono::{DateTime, Local};
use serde_json::{Value, json};
use std::collections::BTreeSet;
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::time::Instant;
use tacito_audio::{CaptureRequest, Captured};
use tacito_core::archive::{self, NewMeeting};
use tacito_core::commands::{self, Lane};
use tacito_core::config::SystemAudio;
use tacito_core::detection::StopReason;
use tacito_core::events::{self, Event};
use tacito_core::flow::{FlowPhase, RecordDecision, RecordRequest};
use tacito_core::l10n::Phrase;
use tacito_core::meta::{self, MeetingKind, Recording};
use tacito_core::notes::{self, Cleanup};
use tacito_core::process::{self, Cancellation};
use tacito_core::{brief, files, lock, log, marks, meeting_files, phrase, pipeline, text};

pub struct Active {
    pub folder: PathBuf,
    pub title: String,
    pub started: Instant,
    pub since: DateTime<Local>,
    pub with_screen: bool,
    pub capturing: bool,
    incidents: Vec<String>,
}

struct Outcome {
    folder: PathBuf,
    recording: Recording,
}

impl Active {
    pub fn seconds(&self) -> f64 {
        if self.capturing { self.started.elapsed().as_secs_f64() } else { 0.0 }
    }
}

impl Engine {
    pub fn can_record(&self) -> bool {
        self.active.is_none() && self.flow.phase != FlowPhase::Starting && !self.flow.terminating
    }

    pub fn stopping(&self) -> bool {
        self.flow.phase == FlowPhase::Stopping
    }

    pub fn record_now(&mut self, with_screen: Option<bool>, source: &'static str) {
        let app = self.machine.app.clone();
        self.record(RecordRequest { app, with_screen, source });
    }

    fn record(&mut self, request: RecordRequest) {
        match self.flow.record(&request, self.active.is_some()) {
            RecordDecision::Refuse => {}
            RecordDecision::AfterStop => {
                self.withdraw_question();
                log!("record: waiting for the previous recording to finish closing");
            }
            RecordDecision::Begin => self.begin(&request),
        }
    }

    fn begin(&mut self, request: &RecordRequest) {
        self.withdraw_question();
        let app = request.app.as_deref();
        let (event, dismissed) = self.take_question_event(app);
        let now = Local::now();
        let title = event.as_ref().map_or_else(|| events::untitled(app, now), |event| event.title.clone());
        let base = self.config.meetings_folder(&self.folders);
        let payload = event.as_ref().map(Event::json);
        let meeting = NewMeeting { title: &title, app, event: payload.as_ref(), kind: MeetingKind::Meeting };
        let folder = match archive::create(&base, &meeting, now) {
            Ok(folder) => folder,
            Err(problem) => {
                self.flow.start_finished();
                self.fail(&phrase!("I could not create the folder: %@", &problem));
                return;
            }
        };
        let shown = files::name_of(&folder);
        log!("record: app={} (from {}) → {shown}", app.unwrap_or("manual"), request.source);
        let with_screen = request.with_screen.unwrap_or_else(|| self.prefers_screen());
        self.last_incident.clear();
        self.active = Some(Active {
            folder: folder.clone(),
            title: title.clone(),
            started: Instant::now(),
            since: now,
            with_screen,
            capturing: false,
            incidents: Vec::new(),
        });
        self.start_capture(app, &folder, &title, event, dismissed);
    }

    fn start_capture(
        &mut self,
        app: Option<&str>,
        folder: &Path,
        title: &str,
        event: Option<Event>,
        dismissed: BTreeSet<String>,
    ) {
        self.machine.start_recording(Local::now(), app, event.clone(), dismissed);
        if let Some(event) = &event {
            self.prepare_brief(event, folder);
        }
        self.open_recording_notes(folder, title);
        let with_screen = self.active.as_ref().is_some_and(|active| active.with_screen);
        let meeting_app = app.and_then(|app| self.config.app_named(app)).cloned();
        let request = CaptureRequest {
            me: folder.join(meeting_files::ME_WAV),
            others: folder.join(meeting_files::OTHERS_WAV),
            app: meeting_app.clone().filter(|_| self.config.system_audio == SystemAudio::App),
            use_meeting_microphone: self.config.use_meeting_microphone,
        };
        let video = folder.join(meeting_files::SCREEN);
        let (recorder, screen) = (Arc::clone(&self.recorder), Arc::clone(&self.screen));
        let folder = folder.to_path_buf();
        let start = move || {
            let sound = recorder.start(request);
            let picture = match (&sound, with_screen) {
                (Ok(()), true) => screen.start(&video, meeting_app.as_ref()),
                _ => Ok(()),
            };
            (sound, picture)
        };
        self.work(Lane::Recorder, start, move |engine, (sound, picture)| {
            engine.capture_started(&folder, sound, picture);
        });
    }

    fn capture_started(&mut self, folder: &Path, sound: Result<(), Phrase>, picture: Result<(), Phrase>) {
        match sound {
            Ok(()) => {
                if let Some(active) = &mut self.active {
                    active.capturing = true;
                    active.started = Instant::now();
                }
                if let Err(problem) = picture {
                    if let Some(active) = &mut self.active {
                        active.with_screen = false;
                    }
                    self.incident(&phrase!("Screen recording does not start: %@", &problem));
                }
                self.flow.start_finished();
            }
            Err(problem) => {
                self.active = None;
                self.flow.start_finished();
                self.machine.stop_by_hand(true);
                self.reset(folder, 0.0, move |engine, kept| {
                    let notes = if kept { phrase!(" Your notes are kept.") } else { Phrase::verbatim("") };
                    engine.fail(&phrase!("I could not record: %@", &problem).followed_by(notes));
                });
            }
        }
    }

    pub fn incident(&mut self, incident: &Phrase) {
        log!("recording: {}", incident.english);
        self.last_incident.clone_from(&incident.text);
        if let Some(active) = &mut self.active {
            let seconds = active.seconds();
            active.incidents.push(meta::incident(&incident.text, seconds));
        }
    }

    pub fn stop_by_hand(&mut self, discard: bool) {
        self.machine.stop_by_hand(!self.apps_with_microphone().is_empty());
        self.stop(if discard { StopReason::Discarded } else { StopReason::ByHand }, discard);
    }

    pub fn stop(&mut self, reason: StopReason, discard: bool) {
        let recording = self.active.as_ref().is_some_and(|active| active.capturing);
        if !self.flow.stop(recording) {
            return;
        }
        self.background.cancel();
        log!("stop: {reason:?}");
        self.collect(move |engine, outcome| match outcome {
            Some(outcome) => engine.finish(outcome, reason, discard),
            None => engine.closed(),
        });
    }

    fn collect(&mut self, then: impl FnOnce(&mut Engine, Option<Outcome>) + Send + 'static) {
        let (recorder, screen) = (Arc::clone(&self.recorder), Arc::clone(&self.screen));
        let stop = move || (screen.stop(), recorder.stop());
        self.work(Lane::Recorder, stop, move |engine, (video, captured)| {
            let outcome = engine.active.take().map(|active| outcome(active, captured, video));
            then(engine, outcome);
        });
    }

    fn finish(&mut self, outcome: Outcome, reason: StopReason, discard: bool) {
        self.save_notes();
        let title = self.title_of(&outcome.folder);
        let duration = outcome.recording.duration;
        if !discard && duration >= self.config.min_seconds {
            let minutes = (duration / 60.0).round().max(1.0) as i64;
            self.close(outcome, move |engine, folder| {
                engine.recording_notes_finished(folder, false);
                let body = engine.finished_text(minutes, reason);
                let title = text!("Recording finished: %@", title);
                let finished = folder.to_path_buf();
                engine.guess_project(folder, move |engine, project| {
                    engine.announce_finished(title, body, finished.clone(), project);
                    engine.process(&finished);
                    engine.closed();
                });
            });
            return;
        }
        let least = self.config.min_seconds as i64;
        self.reset(&outcome.folder, duration, move |engine, kept| {
            let (heading, mut body) = if discard {
                (text!("Recording discarded"), title)
            } else {
                (text!("Recording too short"), text!("Less than %lld s: not saving it.", least))
            };
            if kept {
                body.push_str(&text!(" Your notes are kept."));
            }
            engine.notify(&heading, &body, None);
            engine.closed();
        });
    }

    fn finished_text(&self, minutes: i64, reason: StopReason) -> String {
        match self.pipeline_problem() {
            Some(problem) => text!("%lld min · %@. %@", minutes, &reason.phrase(), &problem),
            None => text!("%lld min · %@. Transcribing in the background…", minutes, &reason.phrase()),
        }
    }

    fn closed(&mut self) {
        if let Some(pending) = self.flow.stop_finished() {
            self.record(pending);
        }
    }

    fn close(&mut self, outcome: Outcome, then: impl FnOnce(&mut Engine, &Path) + Send + 'static) {
        let Outcome { folder, recording } = outcome;
        let target = folder.clone();
        let close = move || archive::close(&target, &recording, lock::DEFAULT_WAIT);
        self.work(Lane::Files, close, move |engine, closed| {
            if let Err(problem) = closed {
                let name = files::name_of(&folder);
                engine.fail(&phrase!("I could not close %@: %@", name, &problem));
            }
            then(engine, &folder);
        });
    }

    fn reset(&mut self, folder: &Path, duration: f64, then: impl FnOnce(&mut Engine, bool) + Send + 'static) {
        let open = self.notebook.as_ref().filter(|notebook| notebook.store.folder == folder);
        let has_notes = open.map(|notebook| notebook.store.has_content()).unwrap_or_else(|| {
            let path = meeting_files::path(meeting_files::NOTES_MARKDOWN, folder);
            fs::read_to_string(path).is_ok_and(|text| marks::has_content(&text))
        });
        if notes::cleanup(&files::names_in(folder), has_notes) == Cleanup::DeleteFolder {
            self.forget_notebook(folder);
        }
        let target = folder.to_path_buf();
        let folder = target.clone();
        let clean = move || clean_up(&target, has_notes, duration);
        self.work(Lane::Files, clean, move |engine, cleaned| {
            let kept = cleaned.unwrap_or_else(|problem| {
                let name = files::name_of(&folder);
                engine.fail(&phrase!("I could not close %@: %@", name, &problem));
                true
            });
            engine.recording_notes_finished(&folder, kept);
            if kept {
                engine.index_notes(&folder);
            } else if !folder.exists() {
                engine.forget_notebook(&folder);
            }
            then(engine, kept);
        });
    }

    pub fn close_for_quit(&mut self) {
        let recording = self.active.is_some();
        if !recording || !self.flow.stop(recording) {
            return;
        }
        self.collect(|engine, outcome| match outcome {
            Some(outcome) => engine.close(outcome, |engine, _| engine.closed()),
            None => engine.closed(),
        });
    }

    fn title_of(&self, folder: &Path) -> String {
        let fields = archive::read(folder);
        meta::text_of(&fields, "title").map_or_else(|| files::name_of(folder), str::to_owned)
    }

    pub fn process(&mut self, folder: &Path) {
        if self.queue.add(folder) {
            self.process_next();
        }
    }

    pub fn retry_pending(&mut self) {
        if self.pipeline_problem().is_some() {
            return;
        }
        self.ask_pipeline(commands::pending(), Cancellation::default(), |engine, listed| {
            let folders = listed.unwrap_or_default();
            for folder in folders.as_array().into_iter().flatten().filter_map(Value::as_str) {
                if engine.active.as_ref().is_none_or(|active| active.folder != Path::new(folder)) {
                    engine.process(Path::new(folder));
                }
            }
        });
    }

    fn process_next(&mut self) {
        if self.quitting.is_some() {
            return;
        }
        let Some(folder) = self.queue.start_next() else { return };
        let Some(pipeline) = self.pipeline() else {
            self.queue.finished();
            return;
        };
        log!("pipeline: processing {}", files::name_of(&folder));
        let arguments = ["process".to_owned(), folder.display().to_string()];
        let mut request = pipeline.request(&arguments, pipeline::PROCESS_LIMIT);
        request.log_file = Some(folder.join(meeting_files::PIPELINE_LOG));
        self.processing = Cancellation::default();
        let cancellation = self.processing.clone();
        let work = move || process::run(&request, &cancellation);
        self.work(Lane::Processing, work, move |engine, result| {
            engine.queue.finished();
            engine.processed(&folder, result.map(|output| output.code).map_err(|failure| failure.phrase()));
            engine.process_next();
        });
    }

    fn processed(&mut self, folder: &Path, result: Result<i32, Phrase>) {
        if self.quitting.is_some() {
            return;
        }
        let fields = archive::read(folder);
        let title = self.title_of(folder);
        let state = meta::text_of(&fields, "state").unwrap_or_default();
        match result {
            Ok(_) if meta::is_processed(state) => self.announce_transcript(folder, &title),
            Ok(code) => {
                let reason = meta::text_of(&fields, "error").map(Phrase::verbatim);
                let reason = reason.unwrap_or_else(|| phrase!("code %d", i64::from(code)));
                self.processing_failed(&title, &reason);
            }
            Err(problem) => self.processing_failed(&title, &problem),
        }
        if meeting_files::path(meeting_files::NOTES_MARKDOWN, folder).exists() {
            self.save_notes();
            self.index_notes(folder);
        } else {
            self.refresh_recent();
        }
        self.meeting_changed(folder);
    }

    fn announce_transcript(&mut self, folder: &Path, title: &str) {
        let unnamed = crate::meeting::unnamed_voices(folder);
        let mut body = text!("Tap to open it.");
        if unnamed > 0 {
            body.push(' ');
            body.push_str(&text!(
                "%lld unnamed voices: name them in Tácito › Recent meetings › Voices.",
                unnamed as i64
            ));
        }
        let target = folder.display().to_string();
        self.notify(&text!("Transcript ready: %@", title), &body, Some(&target));
    }

    fn processing_failed(&mut self, title: &str, reason: &Phrase) {
        self.fail(&phrase!(
            "I could not transcribe “%@”: %@. The audio is kept; check pipeline.log.",
            title,
            reason
        ));
    }

    pub fn recording_events(&self) -> Vec<Event> {
        let since = self.machine.recording_start.filter(|_| self.active.is_some() && !self.stopping());
        since.map(|since| self.candidates(self.machine.app.as_deref(), Some(since))).unwrap_or_default()
    }

    pub fn change_event(&mut self, index: usize) {
        let Some(folder) = self.active.as_ref().filter(|active| active.capturing).map(|a| a.folder.clone())
        else {
            return;
        };
        if self.stopping() {
            return;
        }
        let event = self.recording_events().into_iter().nth(index);
        let started = self.active.as_ref().map_or_else(Local::now, |active| active.since);
        let title = event.as_ref().map_or_else(
            || events::untitled(self.machine.app.as_deref(), started),
            |event| event.title.clone(),
        );
        let (target, new_title, payload) = (folder.clone(), title.clone(), event.as_ref().map(Event::json));
        let change = move || archive::reassign(&target, &new_title, payload.as_ref(), lock::DEFAULT_WAIT);
        self.work(Lane::Files, change, move |engine, changed| match changed {
            Ok(()) => engine.event_changed(&folder, title, event),
            Err(problem) => engine.fail(&phrase!("I could not change the event: %@", &problem)),
        });
    }

    fn event_changed(&mut self, folder: &Path, title: String, event: Option<Event>) {
        let Some(active) = self.active.as_mut().filter(|active| active.folder == folder) else { return };
        log!("record: event changed by hand ({})", if event.is_some() { "calendar" } else { "none" });
        active.title.clone_from(&title);
        self.machine.change_recording_event(event.clone());
        if let Some(notebook) = self.notebook.as_mut().filter(|notebook| notebook.store.folder == folder) {
            notebook.title = title;
        }
        match event {
            Some(event) => self.prepare_brief(&event, folder),
            None => {
                self.briefs.supersede(folder);
            }
        }
        self.meeting_changed(folder);
    }

    fn prepare_brief(&mut self, event: &Event, folder: &Path) {
        let participants = event
            .attendees
            .iter()
            .map(|attendee| attendee.email.clone().unwrap_or_else(|| attendee.name.clone()))
            .collect();
        let wanted = brief::BriefEvent {
            title: event.title.clone(),
            start: event.start,
            end: event.end,
            participants,
        };
        let run = self.briefs.launch(folder);
        let command = commands::brief(&wanted, folder);
        let folder = folder.to_path_buf();
        self.ask_pipeline(command, Cancellation::default(), move |engine, result| {
            engine.brief_finished(&folder, run, result);
        });
    }

    fn brief_finished(&mut self, folder: &Path, run: u64, result: Result<Value, Phrase>) {
        let finish = self.briefs.finish(folder, run, result.is_ok());
        let edited = self.edited_goals.as_ref().filter(|(edited, _)| edited == folder);
        let edited = edited.map(|(_, goals)| goals.clone());
        if finish.clear_file {
            let goals = edited.clone().unwrap_or_default();
            self.rewrite_brief(folder, move |_| Some(brief::with_goals(Some(&brief::cleared()), &goals)));
        }
        if finish.current {
            if let (Ok(new), Some(edited)) = (&result, edited) {
                let mut goals = brief::goals_in(new);
                let known: BTreeSet<String> = goals.iter().map(|goal| goal.text.clone()).collect();
                goals.extend(edited.into_iter().filter(|goal| !known.contains(&goal.text)));
                self.save_goals(folder, goals);
            }
            let problem = result.err().map(|problem| problem.text);
            let running = self.briefs.is_running(folder);
            self.tell("brief", json!({"folder": folder, "error": problem, "loading": running}));
        }
        self.meeting_changed(folder);
    }

    pub fn save_goals(&mut self, folder: &Path, goals: Vec<brief::Goal>) {
        self.edited_goals = Some((folder.to_path_buf(), goals.clone()));
        self.rewrite_brief(folder, move |data| Some(brief::with_goals(data.as_deref(), &goals)));
    }

    fn rewrite_brief(
        &mut self,
        folder: &Path,
        change: impl FnOnce(Option<Vec<u8>>) -> Option<Vec<u8>> + Send + 'static,
    ) {
        let target = folder.to_path_buf();
        let folder = target.clone();
        let rewrite = move || archive::rewrite(meeting_files::BRIEF, &target, lock::DEFAULT_WAIT, change);
        self.work(Lane::Files, rewrite, move |engine, saved| {
            let problem = saved.err().map(|problem| {
                log!("brief: not saving the goals: {}", problem.english);
                text!("I could not save the goals: %@", &problem)
            });
            engine.tell("goals", json!({"folder": folder, "error": problem}));
            engine.meeting_changed(&folder);
        });
    }

    fn open_recording_notes(&mut self, folder: &Path, title: &str) {
        if self.join_recording(folder, title) || !self.preferences.get().open_notes {
            return;
        }
        self.open_notebook(folder, title, true, false);
        self.show(NOTES, json!({}));
    }
}

fn outcome(active: Active, captured: Captured, video: Option<Value>) -> Outcome {
    let recording = Recording {
        duration: captured.seconds.iter().copied().fold(0.0, f64::max),
        microphones: captured.microphones,
        sources: captured.sources,
        incidents: active.incidents,
        inserted_silence: captured.inserted_silence,
        screen: video,
        has_notes: false,
    };
    Outcome { folder: active.folder, recording }
}

fn clean_up(folder: &Path, has_notes: bool, duration: f64) -> Result<bool, Phrase> {
    match notes::cleanup(&files::names_in(folder), has_notes) {
        Cleanup::DeleteFolder => {
            fs::remove_dir_all(folder).map_err(|error| Phrase::verbatim(error.to_string()))?;
            Ok(false)
        }
        Cleanup::RemoveMedia(media) => {
            for name in media {
                let _ = fs::remove_file(folder.join(name));
            }
            archive::convert_to_note(folder, duration, lock::DEFAULT_WAIT)?;
            log!("recording not saved, but with notes: {} stays as a note", files::name_of(folder));
            Ok(true)
        }
        Cleanup::LeaveAlone => {
            log!("not deleting {}: it has files that are not mine", files::name_of(folder));
            Ok(false)
        }
    }
}
