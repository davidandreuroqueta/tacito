use crate::MicrophoneUser;
use std::collections::{BTreeMap, BTreeSet};
use tacito_core::config::MeetingApp;

pub const OWN_PREFIX: &str = "tacito-";
const CAPTURE: &str = "Stream/Input/Audio";
const PLAYBACK: &str = "Stream/Output/Audio";
const SINK: &str = "Audio/Sink";
const SOURCE: &str = "Audio/Source";

pub type Properties = BTreeMap<String, String>;

#[derive(Clone, Debug, Default)]
pub struct Node {
    pub properties: Properties,
    pub running: bool,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Port {
    pub node: u32,
    pub output: bool,
    pub channel: String,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub struct Wire {
    pub output_node: u32,
    pub output_port: u32,
    pub input_node: u32,
    pub input_port: u32,
}

#[derive(Debug, Default)]
pub struct Graph {
    pub nodes: BTreeMap<u32, Node>,
    pub ports: BTreeMap<u32, Port>,
    pub links: BTreeMap<u32, Wire>,
    pub clients: BTreeMap<u32, Properties>,
}

impl Node {
    fn property(&self, key: &str) -> &str {
        self.properties.get(key).map(String::as_str).unwrap_or_default()
    }

    fn is_own(&self) -> bool {
        self.property("node.name").starts_with(OWN_PREFIX)
    }
}

pub fn text<'a>(properties: &'a Properties, keys: &[&str]) -> Option<&'a String> {
    keys.iter().find_map(|key| properties.get(*key).filter(|value| !value.is_empty()))
}

impl Graph {
    pub fn remove(&mut self, id: u32) {
        self.nodes.remove(&id);
        self.ports.remove(&id);
        self.links.remove(&id);
        self.clients.remove(&id);
    }

    pub fn microphone_users(&self, program_of: &dyn Fn(u32) -> Option<String>) -> Vec<MicrophoneUser> {
        let listening = self.nodes.iter().filter(|(id, node)| {
            node.running
                && node.property("media.class") == CAPTURE
                && !node.is_own()
                && !self.hears_the_system(**id)
        });
        listening.map(|(_, node)| self.user(node, program_of)).collect()
    }

    fn hears_the_system(&self, id: u32) -> bool {
        let Some(node) = self.nodes.get(&id) else { return false };
        node.property("stream.capture.sink") == "true"
            || node.property("stream.monitor") == "true"
            || self.hears_a_speaker(id)
    }

    fn user(&self, node: &Node, program_of: &dyn Fn(u32) -> Option<String>) -> MicrophoneUser {
        let client = node.property("client.id").parse().ok().and_then(|id: u32| self.clients.get(&id));
        let empty = Properties::new();
        let client = client.unwrap_or(&empty);
        let number =
            |properties: &Properties, key: &str| properties.get(key).and_then(|pid| pid.parse().ok());
        let process = number(&node.properties, "application.process.id")
            .or_else(|| number(client, "application.process.id"))
            .or_else(|| number(client, "pipewire.sec.pid"));
        let binary = text(&node.properties, &["application.process.binary"])
            .or_else(|| text(client, &["application.process.binary"]))
            .cloned()
            .or_else(|| process.and_then(program_of));
        let name = || text(&node.properties, &["application.name", "node.name"]).cloned();
        let identity = text(client, &["pipewire.access.portal.app_id"])
            .or_else(|| text(&node.properties, &["pipewire.access.portal.app_id", "application.id"]));
        let programs = binary.or_else(name).into_iter().chain(identity.cloned()).collect();
        MicrophoneUser { programs, process }
    }

    fn source_of(&self, input: u32) -> Option<&Node> {
        let wire = self.links.values().find(|wire| wire.input_node == input)?;
        self.nodes.get(&wire.output_node)
    }

    pub fn has_microphone(&self) -> bool {
        self.nodes.values().any(|node| node.property("media.class").starts_with(SOURCE))
    }

    pub fn hears_a_speaker(&self, input: u32) -> bool {
        self.source_of(input).is_some_and(|source| source.property("media.class") == SINK)
    }

    pub fn name_of_source(&self, input: u32) -> Option<String> {
        let source = self.source_of(input)?;
        text(&source.properties, &["node.description", "node.nick", "node.name"]).cloned()
    }

    pub fn microphone_of(
        &self,
        app: &MeetingApp,
        program_of: &dyn Fn(u32) -> Option<String>,
    ) -> Option<String> {
        let listening = self.nodes.iter().filter(|(id, node)| {
            node.property("media.class") == CAPTURE
                && node.running
                && !node.is_own()
                && !self.hears_the_system(**id)
        });
        let source = listening
            .filter(|(_, node)| runs_as(app, &self.user(node, program_of)))
            .find_map(|(id, _)| self.source_of(*id))?;
        text(&source.properties, &["object.serial"]).cloned()
    }

    pub fn wires_to(
        &self,
        capture: u32,
        app: &MeetingApp,
        program_of: &dyn Fn(u32) -> Option<String>,
    ) -> BTreeSet<Wire> {
        let speaking = self.nodes.iter().filter(|(_, node)| {
            node.property("media.class") == PLAYBACK
                && !node.is_own()
                && runs_as(app, &self.user(node, program_of))
        });
        speaking.flat_map(|(id, _)| self.wires_between(*id, capture)).collect()
    }

    fn wires_between(&self, speaker: u32, capture: u32) -> Vec<Wire> {
        let ports = |node: u32, output: bool| {
            self.ports.iter().filter(move |(_, port)| port.node == node && port.output == output)
        };
        let outputs: Vec<_> = ports(speaker, true).collect();
        let mut wires = Vec::new();
        for (input_port, input) in ports(capture, false) {
            let same = outputs.iter().filter(|(_, output)| output.channel == input.channel);
            let mut chosen: Vec<u32> = same.map(|(id, _)| **id).collect();
            if chosen.is_empty() {
                chosen.extend(outputs.first().map(|(id, _)| **id));
            }
            wires.extend(chosen.into_iter().map(|output_port| Wire {
                output_node: speaker,
                output_port,
                input_node: capture,
                input_port: *input_port,
            }));
        }
        wires
    }
}

fn runs_as(app: &MeetingApp, user: &MicrophoneUser) -> bool {
    user.programs.iter().any(|program| app.runs_as(program))
}

#[cfg(test)]
mod tests {
    use super::{Graph, Node, Port, Wire};
    use tacito_core::config::MeetingApp;

    fn node(class: &str, pairs: &[(&str, &str)]) -> Node {
        let mut properties: super::Properties =
            pairs.iter().map(|(key, value)| ((*key).to_owned(), (*value).to_owned())).collect();
        properties.insert("media.class".into(), class.into());
        Node { properties, running: true }
    }

    fn port(node: u32, output: bool, channel: &str) -> Port {
        Port { node, output, channel: channel.into() }
    }

    fn wire(output_node: u32, output_port: u32, input_node: u32, input_port: u32) -> Wire {
        Wire { output_node, output_port, input_node, input_port }
    }

    fn zoom() -> MeetingApp {
        MeetingApp { name: "Zoom".into(), bundles: vec!["zoom".into()], browser: false }
    }

    fn meeting() -> Graph {
        let mut graph = Graph::default();
        let headset = [("node.description", "Headset"), ("object.serial", "410")];
        graph.nodes.insert(1, node("Audio/Source", &headset));
        graph.nodes.insert(2, node("Audio/Sink", &[("node.name", "speakers")]));
        let zoom = [("application.process.binary", "zoom"), ("application.process.id", "77")];
        graph.nodes.insert(3, node("Stream/Input/Audio", &zoom));
        graph.nodes.insert(4, node("Stream/Output/Audio", &zoom));
        graph.nodes.insert(5, node("Stream/Input/Audio", &[("node.name", "tacito-others")]));
        graph.nodes.insert(6, node("Stream/Input/Audio", &[("application.name", "obs")]));
        graph.nodes.insert(7, node("Stream/Output/Audio", &[("application.process.binary", "mpv")]));
        graph.links.insert(90, wire(1, 10, 3, 30));
        graph.links.insert(91, wire(2, 20, 6, 60));
        for (id, entry) in [
            (40, port(4, true, "FL")),
            (41, port(4, true, "FR")),
            (50, port(5, false, "FL")),
            (51, port(5, false, "FR")),
            (70, port(7, true, "MONO")),
        ] {
            graph.ports.insert(id, entry);
        }
        graph
    }

    #[test]
    fn only_apps_that_hear_a_microphone_count() {
        let users = meeting().microphone_users(&|_| None);
        assert_eq!(users.len(), 1);
        assert_eq!((users[0].programs.clone(), users[0].process), (vec!["zoom".to_owned()], Some(77)));
        let mut muted = meeting();
        muted.nodes.get_mut(&3).unwrap().running = false;
        assert!(muted.microphone_users(&|_| None).is_empty());
    }

    #[test]
    fn a_stream_without_its_program_is_identified_by_its_client() {
        let mut graph = Graph::default();
        graph.nodes.insert(1, node("Stream/Input/Audio", &[("client.id", "9"), ("node.name", "capture")]));
        let client = [("pipewire.sec.pid", "5"), ("pipewire.access.portal.app_id", "us.zoom.Zoom")];
        let client = client.iter().map(|(key, value)| ((*key).to_owned(), (*value).to_owned())).collect();
        graph.clients.insert(9, client);
        let known = graph.microphone_users(&|pid| (pid == 5).then(|| "zoom.real".to_owned()));
        assert_eq!(known[0].programs, ["zoom.real", "us.zoom.Zoom"]);
        assert_eq!(graph.microphone_users(&|_| None)[0].programs, ["capture", "us.zoom.Zoom"]);
    }

    #[test]
    fn the_microphone_of_the_meeting_is_the_one_the_app_hears() {
        let graph = meeting();
        assert_eq!(graph.microphone_of(&zoom(), &|_| None).as_deref(), Some("410"));
        assert_eq!(graph.name_of_source(3).as_deref(), Some("Headset"));
        assert_eq!(graph.name_of_source(5), None);
    }

    #[test]
    fn a_speaker_is_not_a_microphone() {
        let mut graph = meeting();
        assert!(graph.has_microphone() && graph.hears_a_speaker(6) && !graph.hears_a_speaker(3));
        graph.remove(1);
        assert!(!graph.has_microphone());
    }

    #[test]
    fn the_output_of_the_app_is_wired_channel_by_channel() {
        let wires: Vec<Wire> = meeting().wires_to(5, &zoom(), &|_| None).into_iter().collect();
        assert_eq!(wires, [wire(4, 40, 5, 50), wire(4, 41, 5, 51)]);
        let mpv = MeetingApp { name: "mpv".into(), bundles: vec!["mpv".into()], browser: false };
        let mono: Vec<Wire> = meeting().wires_to(5, &mpv, &|_| None).into_iter().collect();
        assert_eq!(mono, [wire(7, 70, 5, 50), wire(7, 70, 5, 51)]);
        let mut gone = meeting();
        gone.remove(4);
        assert!(gone.wires_to(5, &zoom(), &|_| None).is_empty());
    }
}
