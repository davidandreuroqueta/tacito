use crate::linux::graph::{Graph, Wire};
use crate::linux::session::{Notify, program_of};
use crate::linux::streams::{Attempt, Capturing, Origin, seconds_now};
use crate::tracks::{Side, Track};
use crate::{CaptureRequest, Captured, Levels, Notice};
use pipewire::core::CoreRc;
use pipewire::link::Link;
use pipewire::properties::PropertiesBox;
use std::cell::RefCell;
use std::collections::BTreeMap;
use std::collections::btree_map::Entry;
use std::rc::Rc;
use std::sync::Arc;
use tacito_core::config::MeetingApp;
use tacito_core::l10n::Phrase;
use tacito_core::{log, phrase};

const MICROPHONE_SILENCE_S: f64 = 3.0;
const APP_SILENCE_S: f64 = 10.0;

pub struct Capture {
    request: CaptureRequest,
    started: f64,
    me: Rc<RefCell<Track>>,
    others: Rc<RefCell<Track>>,
    levels: Arc<Levels>,
    microphone: Option<Capturing>,
    system: Option<Capturing>,
    wires: BTreeMap<Wire, Link>,
    target: Option<String>,
    silent_microphone: bool,
    refused: bool,
}

impl Capture {
    pub fn create(request: CaptureRequest, levels: &Arc<Levels>) -> Result<Capture, Phrase> {
        let started = seconds_now();
        let track = |side: Side| {
            let track = Track::create(side, &request, started);
            let track = track
                .map_err(|error| phrase!("%@.wav: could not write (%@)", side.name(), error.to_string()));
            track.map(|track| Rc::new(RefCell::new(track)))
        };
        let (me, others) = (track(Side::Me)?, track(Side::Others)?);
        Ok(Capture {
            request,
            started,
            me,
            others,
            levels: Arc::clone(levels),
            microphone: None,
            system: None,
            wires: BTreeMap::new(),
            target: None,
            silent_microphone: false,
            refused: false,
        })
    }

    pub fn connect(&mut self, core: &CoreRc, graph: &Graph) -> Result<(), Phrase> {
        self.disconnect();
        self.target = self.meeting_microphone(graph);
        let microphone = self.open_microphone(core, graph);
        let origin = if self.request.app.is_some() { Origin::Wired } else { Origin::WholeSystem };
        let system = self.open_system(core, &origin);
        for (side, result) in [("microphone", &microphone), ("system audio", &system)] {
            if let Err(error) = result {
                log!("recording: no {side}: {error}");
            }
        }
        if microphone.is_err() && system.is_err() {
            return Err(phrase!("could not record either the microphone or the meeting audio"));
        }
        Ok(())
    }

    pub fn disconnect(&mut self) {
        self.wires.clear();
        self.microphone = None;
        self.system = None;
    }

    fn open_microphone(&mut self, core: &CoreRc, graph: &Graph) -> Attempt<()> {
        self.microphone = None;
        if !graph.has_microphone() {
            return Ok(());
        }
        let origin = Origin::Microphone(self.target.clone());
        self.microphone = Some(Capturing::open(core, &origin, &self.me, &self.levels)?);
        Ok(())
    }

    fn open_system(&mut self, core: &CoreRc, origin: &Origin) -> Attempt<()> {
        self.wires.clear();
        self.system = None;
        self.system = Some(Capturing::open(core, origin, &self.others, &self.levels)?);
        Ok(())
    }

    fn meeting_microphone(&self, graph: &Graph) -> Option<String> {
        let app = self.request.app.as_ref().filter(|_| self.request.use_meeting_microphone)?;
        graph.microphone_of(app, &program_of)
    }

    pub fn graph_changed(&mut self, core: &CoreRc, graph: &Graph) {
        if let (Some(app), Some(system)) = (self.request.app.clone(), &self.system) {
            let node = system.node();
            self.rewire(core, graph, &app, node);
        }
        let wanted = self.meeting_microphone(graph);
        if wanted.is_some() && wanted != self.target {
            self.target = wanted;
            self.reopen_microphone(core, graph);
        }
        match &self.microphone {
            Some(microphone) if graph.hears_a_speaker(microphone.node()) => {
                log!("recording: the system offers its own output as the microphone; it is not used");
                self.microphone = None;
                self.refused = true;
            }
            None if !self.refused && graph.has_microphone() => self.reopen_microphone(core, graph),
            _ => {}
        }
        self.refused &= graph.has_microphone();
    }

    fn reopen_microphone(&mut self, core: &CoreRc, graph: &Graph) {
        if let Err(error) = self.open_microphone(core, graph) {
            log!("recording: the microphone does not open: {error}");
        }
    }

    fn rewire(&mut self, core: &CoreRc, graph: &Graph, app: &MeetingApp, node: u32) {
        let wanted = graph.wires_to(node, app, &program_of);
        self.wires.retain(|wire, _| wanted.contains(wire));
        for wire in wanted {
            let Entry::Vacant(place) = self.wires.entry(wire) else { continue };
            match core.create_object::<Link>("link-factory", &link_properties(wire)) {
                Ok(link) => drop(place.insert(link)),
                Err(error) => log!("recording: the audio of the app cannot be linked: {error}"),
            }
        }
        if !self.wires.is_empty() {
            self.others.borrow_mut().comes_from(&app.name);
        }
    }

    pub fn check(&mut self, core: Option<&CoreRc>, graph: &Graph, notify: &Notify) {
        let now = seconds_now();
        for track in [&self.me, &self.others] {
            let failure = track.borrow_mut().take_failure();
            failure.into_iter().for_each(|failure| notify(Notice::Incident(failure)));
        }
        self.name_microphone(graph, notify);
        self.watch_microphone(now, notify);
        let Some(core) = core else { return };
        if self.request.app.is_some() && self.wires.is_empty() {
            self.widen(core, now, notify);
        }
        if self.request.app.is_none()
            && let Some(sink) = self.system.as_ref().and_then(|system| graph.name_of_source(system.node()))
        {
            self.others.borrow_mut().comes_from(&phrase!("the whole system (%@)", &sink).text);
        }
    }

    fn name_microphone(&self, graph: &Graph, notify: &Notify) {
        let name = self.microphone.as_ref().and_then(|microphone| graph.name_of_source(microphone.node()));
        let Some(name) = name else { return };
        let mut me = self.me.borrow_mut();
        let first = me.history.is_empty();
        if me.comes_from(&name) && !first {
            let reason = phrase!("default input changed");
            notify(Notice::Incident(phrase!("Microphone re-hooked (%@): %@", &reason, &name)));
        }
    }

    fn watch_microphone(&mut self, now: f64, notify: &Notify) {
        let silent = now - self.me.borrow().last_block > MICROPHONE_SILENCE_S;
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

    fn widen(&mut self, core: &CoreRc, now: f64, notify: &Notify) {
        let quiet_since = self.others.borrow().last_block.max(self.started);
        if now - quiet_since < APP_SILENCE_S {
            return;
        }
        let app = self.request.app.take().map(|app| app.name).unwrap_or_default();
        match self.open_system(core, &Origin::WholeSystem) {
            Ok(()) => {
                notify(Notice::Incident(phrase!("%@ has no audio yet; recording all the system audio", app)))
            }
            Err(error) => notify(Notice::Incident(phrase!("No meeting audio (%@)", error.to_string()))),
        }
    }

    pub fn finish(mut self) -> Captured {
        self.disconnect();
        let end = seconds_now();
        let mut captured = Captured::default();
        for track in [self.me, self.others] {
            let Ok(track) = Rc::try_unwrap(track) else { continue };
            let side = track.borrow().side;
            self.levels.store(side, 0.0);
            if let Err(error) = track.into_inner().finish(end, &mut captured) {
                log!("recording: {}.wav was not closed: {error}", side.name());
            }
        }
        captured
    }
}

fn link_properties(wire: Wire) -> PropertiesBox {
    [
        ("link.output.node", wire.output_node.to_string()),
        ("link.output.port", wire.output_port.to_string()),
        ("link.input.node", wire.input_node.to_string()),
        ("link.input.port", wire.input_port.to_string()),
        ("object.linger", "false".to_owned()),
    ]
    .into_iter()
    .collect()
}
