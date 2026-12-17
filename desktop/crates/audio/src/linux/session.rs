use crate::linux::Command;
pub use crate::linux::Notify;
use crate::linux::capture::Capture;
use crate::linux::graph::{Graph, Node, Port, Properties, Wire};
use crate::linux::playback::Player;
use crate::{CaptureRequest, Captured, Levels, MicrophoneUser, Notice};
use pipewire::channel::Receiver;
use pipewire::context::ContextRc;
use pipewire::core::{self, CoreRc};
use pipewire::loop_::Timeout;
use pipewire::main_loop::MainLoopRc;
use pipewire::node::{NodeListener, NodeState};
use pipewire::properties::PropertiesBox;
use pipewire::registry::{self, GlobalObject, RegistryRc};
use pipewire::spa::utils::dict::DictRef;
use pipewire::types::ObjectType;
use std::cell::RefCell;
use std::collections::{BTreeMap, VecDeque};
use std::rc::Rc;
use std::sync::Arc;
use std::time::{Duration, Instant};
use std::{fs, process};
use tacito_core::l10n::Phrase;
use tacito_core::{log, phrase};

const CHECK_EVERY: Duration = Duration::from_secs(1);
const FIRST_RETRY: Duration = Duration::from_secs(2);
const LONGEST_RETRY: Duration = Duration::from_secs(60);
const STREAM_CLASSES: [&str; 2] = ["Stream/Input/Audio", "Stream/Output/Audio"];

pub type Happenings = Rc<RefCell<VecDeque<Happening>>>;

pub enum Happening {
    Asked(Command),
    Added(GlobalObject<PropertiesBox>),
    Removed(u32),
    Changed(u32, bool, Properties),
    Lost(String),
    ClipEnded,
}

struct Connection {
    core: CoreRc,
    registry: RegistryRc,
    nodes: BTreeMap<u32, (pipewire::node::Node, NodeListener)>,
    _core_listener: core::Listener,
    _registry_listener: registry::Listener,
}

struct Session {
    main_loop: MainLoopRc,
    happenings: Happenings,
    notify: Notify,
    levels: Arc<Levels>,
    connection: Option<Connection>,
    retry: Duration,
    retry_at: Option<Instant>,
    graph: Graph,
    users: Vec<MicrophoneUser>,
    capture: Option<Capture>,
    checked: Instant,
    player: Player,
}

pub fn run(commands: Receiver<Command>, notify: Notify, levels: Arc<Levels>) {
    let main_loop = match MainLoopRc::new(None) {
        Ok(main_loop) => main_loop,
        Err(error) => {
            notify(Notice::Unavailable(phrase!("PipeWire is not available (%@)", error.to_string())));
            return;
        }
    };
    let happenings = Happenings::default();
    let asked = Rc::clone(&happenings);
    let attached = main_loop.clone();
    let _receiver = commands.attach(attached.loop_(), move |command| {
        asked.borrow_mut().push_back(Happening::Asked(command));
    });
    let mut session = Session {
        main_loop,
        happenings,
        notify,
        levels,
        connection: None,
        retry: FIRST_RETRY,
        retry_at: Some(Instant::now()),
        graph: Graph::default(),
        users: Vec::new(),
        capture: None,
        checked: Instant::now(),
        player: Player::default(),
    };
    loop {
        session.turn();
    }
}

pub fn program_of(process: u32) -> Option<String> {
    let program = fs::read_link(format!("/proc/{process}/exe")).ok()?;
    Some(program.file_name()?.to_string_lossy().into_owned())
}

fn owned(properties: Option<&DictRef>) -> Properties {
    let entries = properties.into_iter().flat_map(DictRef::iter);
    entries.map(|(key, value)| (key.to_owned(), value.to_owned())).collect()
}

impl Session {
    fn turn(&mut self) {
        if self.retry_at.is_some_and(|at| at <= Instant::now()) {
            self.connect();
        }
        self.main_loop.loop_().iterate(self.patience());
        let mut graph_changed = false;
        while let Some(happening) = self.next_happening() {
            graph_changed |= self.handle(happening);
        }
        if graph_changed {
            self.report_users();
            if let (Some(capture), Some(connection)) = (&mut self.capture, &self.connection) {
                capture.graph_changed(&connection.core, &self.graph);
            }
        }
        if self.checked.elapsed() >= CHECK_EVERY
            && let Some(capture) = &mut self.capture
        {
            self.checked = Instant::now();
            let core = self.connection.as_ref().map(|connection| &connection.core);
            capture.check(core, &self.graph, &self.notify);
        }
    }

    fn patience(&self) -> Timeout {
        let retry = self.retry_at.map(|at| at.saturating_duration_since(Instant::now()));
        let check = self.capture.is_some().then_some(CHECK_EVERY);
        match retry.into_iter().chain(check).min() {
            Some(limit) => Timeout::Finite(limit),
            None => Timeout::Infinite,
        }
    }

    fn next_happening(&self) -> Option<Happening> {
        self.happenings.borrow_mut().pop_front()
    }

    fn connect(&mut self) {
        match Connection::open(&self.main_loop, &self.happenings) {
            Ok(connection) => {
                self.retry_at = None;
                self.retry = FIRST_RETRY;
                (self.notify)(Notice::Available);
                if let Some(capture) = &mut self.capture
                    && let Err(failure) = capture.connect(&connection.core, &self.graph)
                {
                    (self.notify)(Notice::Incident(failure));
                }
                self.connection = Some(connection);
            }
            Err(error) => {
                if self.retry == FIRST_RETRY {
                    let failure = phrase!("PipeWire is not available (%@)", error.to_string());
                    (self.notify)(Notice::Unavailable(failure));
                }
                self.retry_at = Some(Instant::now() + self.retry);
                self.retry = (self.retry * 2).min(LONGEST_RETRY);
            }
        }
    }

    fn handle(&mut self, happening: Happening) -> bool {
        match happening {
            Happening::Asked(command) => self.obey(command),
            Happening::Added(object) => return self.add(&object),
            Happening::Removed(id) => {
                self.graph.remove(id);
                if let Some(connection) = &mut self.connection {
                    connection.nodes.remove(&id);
                }
                return true;
            }
            Happening::Changed(id, running, properties) => {
                let node = self.graph.nodes.entry(id).or_default();
                node.running = running;
                node.properties.extend(properties);
                return true;
            }
            Happening::Lost(reason) => self.lose(&reason),
            Happening::ClipEnded => {
                if self.player.stop() {
                    (self.notify)(Notice::ClipEnded);
                }
            }
        }
        false
    }

    fn obey(&mut self, command: Command) {
        match command {
            Command::Start(request, answer) => drop(answer.send(self.start(request))),
            Command::Stop(answer) => {
                let captured = self.capture.take().map_or_else(Captured::default, Capture::finish);
                drop(answer.send(captured));
            }
            Command::Play(clip) => {
                let core = self.connection.as_ref().map(|connection| &connection.core);
                if let Some(notice) = self.player.play(core, clip, &self.happenings) {
                    (self.notify)(notice);
                }
            }
            Command::StopPlayback => drop(self.player.stop()),
        }
    }

    fn start(&mut self, request: CaptureRequest) -> Result<(), Phrase> {
        if self.capture.is_some() {
            return Err(phrase!("a recording is already in progress"));
        }
        let Some(connection) = &self.connection else {
            return Err(phrase!("PipeWire is not available (%@)", phrase!("not connected").text));
        };
        let mut capture = Capture::create(request, &self.levels)?;
        if let Err(failure) = capture.connect(&connection.core, &self.graph) {
            capture.finish();
            return Err(failure);
        }
        self.capture = Some(capture);
        self.checked = Instant::now();
        Ok(())
    }

    fn lose(&mut self, reason: &str) {
        log!("sound: the connection was lost: {reason}");
        self.player.stop();
        if let Some(capture) = &mut self.capture {
            capture.disconnect();
            (self.notify)(Notice::Incident(phrase!("The sound server stopped; waiting for it")));
        }
        self.connection = None;
        self.graph = Graph::default();
        self.report_users();
        self.retry_at = Some(Instant::now() + FIRST_RETRY);
    }

    fn report_users(&mut self) {
        let users = self.graph.microphone_users(&program_of);
        let own = process::id();
        let users: Vec<_> = users.into_iter().filter(|user| user.process != Some(own)).collect();
        if users != self.users {
            self.users.clone_from(&users);
            (self.notify)(Notice::MicrophoneUsers(users));
        }
    }

    fn add(&mut self, object: &GlobalObject<PropertiesBox>) -> bool {
        let properties = owned(object.props.as_ref().map(AsRef::as_ref));
        let number =
            |key: &str| properties.get(key).and_then(|value| value.parse::<u32>().ok()).unwrap_or(u32::MAX);
        match object.type_ {
            ObjectType::Node => {
                let class = properties.get("media.class").map(String::as_str).unwrap_or_default();
                if STREAM_CLASSES.contains(&class)
                    && let Some(connection) = &mut self.connection
                {
                    connection.follow(object, &self.happenings);
                }
                self.graph.nodes.insert(object.id, Node { properties, running: false });
            }
            ObjectType::Port => {
                let output = properties.get("port.direction").is_some_and(|direction| direction == "out");
                let channel = properties.get("audio.channel").cloned().unwrap_or_default();
                self.graph.ports.insert(object.id, Port { node: number("node.id"), output, channel });
            }
            ObjectType::Link => {
                let wire = Wire {
                    output_node: number("link.output.node"),
                    output_port: number("link.output.port"),
                    input_node: number("link.input.node"),
                    input_port: number("link.input.port"),
                };
                self.graph.links.insert(object.id, wire);
            }
            ObjectType::Client => drop(self.graph.clients.insert(object.id, properties)),
            _ => return false,
        }
        true
    }
}

impl Connection {
    fn open(main_loop: &MainLoopRc, happenings: &Happenings) -> Result<Connection, pipewire::Error> {
        let context = ContextRc::new(main_loop, None)?;
        let core = context.connect_rc(None)?;
        let lost = Rc::clone(happenings);
        let core_listener = core
            .add_listener_local()
            .error(move |id, _, _, message| {
                if id == pipewire::core::PW_ID_CORE {
                    lost.borrow_mut().push_back(Happening::Lost(message.to_owned()));
                }
            })
            .register();
        let registry = core.get_registry_rc()?;
        let (added, removed) = (Rc::clone(happenings), Rc::clone(happenings));
        let registry_listener = registry
            .add_listener_local()
            .global(move |object| added.borrow_mut().push_back(Happening::Added(object.to_owned())))
            .global_remove(move |id| removed.borrow_mut().push_back(Happening::Removed(id)))
            .register();
        let nodes = BTreeMap::new();
        Ok(Connection {
            core,
            registry,
            nodes,
            _core_listener: core_listener,
            _registry_listener: registry_listener,
        })
    }

    fn follow(&mut self, object: &GlobalObject<PropertiesBox>, happenings: &Happenings) {
        let Ok(node) = self.registry.bind::<pipewire::node::Node, _>(object) else { return };
        let (id, changed) = (object.id, Rc::clone(happenings));
        let listener = node
            .add_listener_local()
            .info(move |info| {
                let running = matches!(info.state(), NodeState::Running);
                changed.borrow_mut().push_back(Happening::Changed(id, running, owned(info.props())));
            })
            .register();
        self.nodes.insert(id, (node, listener));
    }
}
