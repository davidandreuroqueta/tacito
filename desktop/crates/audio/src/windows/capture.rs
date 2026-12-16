use super::Notify;
use super::devices::{self, Endpoint};
use super::streams::{Shared, Source, Stream, locked, seconds_now};
use crate::tracks::{Side, Track};
use crate::{CaptureRequest, Captured, Levels, Notice};
use std::sync::{Arc, Mutex};
use tacito_core::l10n::Phrase;
use tacito_core::{log, phrase};
use wasapi::Direction;

const MICROPHONE_SILENCE_S: f64 = 3.0;
const APP_SILENCE_S: f64 = 10.0;

pub struct Capture {
    request: CaptureRequest,
    started: f64,
    me: Shared,
    others: Shared,
    levels: Arc<Levels>,
    microphone: Option<Stream>,
    system: Option<Stream>,
    silent_microphone: bool,
}

impl Capture {
    pub fn open(request: CaptureRequest, levels: &Arc<Levels>) -> Result<Capture, Phrase> {
        let started = seconds_now();
        let track = |side: Side| {
            let track = Track::create(side, &request, started);
            let track = track
                .map_err(|error| phrase!("%@.wav: could not write (%@)", side.name(), error.to_string()));
            track.map(|track| Arc::new(Mutex::new(track)))
        };
        let (me, others) = (track(Side::Me)?, track(Side::Others)?);
        let mut capture = Capture {
            request,
            started,
            me,
            others,
            levels: Arc::clone(levels),
            microphone: None,
            system: None,
            silent_microphone: false,
        };
        capture.open_microphone();
        capture.open_system();
        if capture.microphone.is_none() && capture.system.is_none() && capture.request.app.is_none() {
            return Err(phrase!("could not record either the microphone or the meeting audio"));
        }
        Ok(capture)
    }

    fn microphone_endpoint(&self) -> Option<Endpoint> {
        let app = self.request.app.as_ref().filter(|_| self.request.use_meeting_microphone);
        app.and_then(devices::microphone_of).or_else(|| devices::default_endpoint(Direction::Capture))
    }

    fn open_microphone(&mut self) -> bool {
        let Some(endpoint) = self.microphone_endpoint() else {
            self.microphone = None;
            return false;
        };
        let name = endpoint.name.clone();
        let source = Source::Endpoint(endpoint);
        if self.microphone.as_ref().is_some_and(|stream| stream.source == source && !stream.is_lost()) {
            return false;
        }
        self.microphone = None;
        self.microphone = opened(source, &self.me, &self.levels);
        self.microphone.is_some() && locked(&self.me).comes_from(&name)
    }

    fn open_system(&mut self) {
        let (source, name) = match &self.request.app {
            Some(app) => match devices::root_of(app) {
                Some(process) => (Source::Process(process), app.name.clone()),
                None => return,
            },
            None => match devices::default_endpoint(Direction::Render) {
                Some(endpoint) => {
                    let name = phrase!("the whole system (%@)", &endpoint.name).text;
                    (Source::Endpoint(endpoint), name)
                }
                None => return,
            },
        };
        self.system = None;
        self.system = opened(source, &self.others, &self.levels);
        if self.system.is_some() {
            locked(&self.others).comes_from(&name);
        }
    }

    pub fn check(&mut self, notify: &Notify) {
        for track in [&self.me, &self.others] {
            let failure = locked(track).take_failure();
            failure.into_iter().for_each(|failure| notify(Notice::Incident(failure)));
        }
        let first = locked(&self.me).history.is_empty();
        if self.open_microphone() && !first {
            let name = locked(&self.me).history.last().cloned().unwrap_or_default();
            let reason = phrase!("default input changed");
            notify(Notice::Incident(phrase!("Microphone re-hooked (%@): %@", &reason, &name)));
        }
        let now = seconds_now();
        self.watch_microphone(now, notify);
        self.watch_system(now, notify);
    }

    fn watch_microphone(&mut self, now: f64, notify: &Notify) {
        let silent = now - locked(&self.me).last_block > MICROPHONE_SILENCE_S;
        if silent && !self.silent_microphone {
            notify(Notice::Incident(phrase!(
                "No sound arrives from the microphone; it will be recorded when it does"
            )));
        }
        if !silent && self.silent_microphone {
            notify(Notice::Incident(phrase!("The microphone works again")));
        }
        self.silent_microphone = silent;
    }

    fn watch_system(&mut self, now: f64, notify: &Notify) {
        match (&self.system, &self.request.app) {
            (Some(stream), None) if !stream.is_lost() => {
                let wanted = devices::default_endpoint(Direction::Render).map(Source::Endpoint);
                if wanted.is_some_and(|wanted| wanted != stream.source) {
                    self.open_system();
                }
            }
            (Some(stream), Some(app)) if !stream.is_lost() => {
                let moved = !matches!(stream.source, Source::Process(process) if is_running(process));
                if moved && devices::root_of(app).is_some() {
                    self.open_system();
                }
            }
            _ => self.open_system(),
        }
        if self.system.is_none() && self.request.app.is_some() {
            self.widen(now, notify);
        }
    }

    fn widen(&mut self, now: f64, notify: &Notify) {
        let quiet_since = locked(&self.others).last_block.max(self.started);
        if now - quiet_since < APP_SILENCE_S {
            return;
        }
        let app = self.request.app.take().map(|app| app.name).unwrap_or_default();
        self.open_system();
        if self.system.is_some() {
            notify(Notice::Incident(phrase!("%@ has no audio yet; recording all the system audio", app)));
        } else {
            let reason = phrase!("no output device");
            notify(Notice::Incident(phrase!("No meeting audio (%@)", &reason)));
        }
    }

    pub fn finish(mut self) -> Captured {
        self.microphone = None;
        self.system = None;
        let end = seconds_now();
        let mut captured = Captured::default();
        for track in [self.me, self.others] {
            let Some(track) = Arc::into_inner(track) else { continue };
            let track = track.into_inner().unwrap_or_else(std::sync::PoisonError::into_inner);
            let side = track.side;
            self.levels.store(side, 0.0);
            if let Err(error) = track.finish(end, &mut captured) {
                log!("recording: {}.wav was not closed: {error}", side.name());
            }
        }
        captured
    }
}

fn is_running(process: u32) -> bool {
    tacito_core::processes::running().iter().any(|running| running.id == process)
}

fn opened(source: Source, track: &Shared, levels: &Arc<Levels>) -> Option<Stream> {
    match Stream::open(source, track, levels) {
        Ok(stream) => Some(stream),
        Err(error) => {
            log!("recording: no {}: {error}", locked(track).side.name());
            None
        }
    }
}
