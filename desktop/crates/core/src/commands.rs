use crate::brief::{self, BriefEvent};
use crate::l10n::Phrase;
use crate::process::Output;
use crate::reply;
use serde_json::Value;
use std::path::Path;
use std::time::Duration;

const LONGEST_QUESTION: usize = 2000;
const FROM_INPUT: &str = "-";
const LIVE_MODES: [&str; 5] = ["summary", "minute", "five", "questions", "free"];
const SEND_TIME_PER_TASK: u64 = 130;
const SHORTEST_SEND: u64 = 360;
const LONGEST_SEND: u64 = 3600;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum Lane {
    Brief,
    After,
    Read,
    Ask,
    Write,
    LiveQuery,
    LiveBackground,
    LiveRead,
    LiveCards,
    Processing,
    Recorder,
    Files,
    Calendar,
    Setup,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Answer {
    Object,
    List,
    Person,
    Naming,
    Nothing,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Command {
    pub name: String,
    pub arguments: Vec<String>,
    pub lane: Lane,
    pub limit: Duration,
    pub input: Option<String>,
    pub answer: Answer,
}

impl Command {
    fn new(name: &str, arguments: &[&str], lane: Lane, seconds: u64) -> Command {
        Command {
            name: name.to_owned(),
            arguments: arguments.iter().map(|argument| (*argument).to_owned()).collect(),
            lane,
            limit: Duration::from_secs(seconds),
            input: None,
            answer: Answer::Object,
        }
    }

    fn with(mut self, arguments: &[&str]) -> Command {
        self.arguments.extend(arguments.iter().map(|argument| (*argument).to_owned()));
        self
    }

    fn answering(mut self, answer: Answer) -> Command {
        self.answer = answer;
        self
    }

    fn reading(mut self, input: String) -> Command {
        self.input = Some(input);
        self
    }

    pub fn interpret(&self, output: &Output) -> Result<Value, Phrase> {
        match self.answer {
            Answer::Object => reply::parse(&output.text, output.code),
            Answer::List => reply::parse_list(&self.name, &output.text, output.code).map(Value::Array),
            Answer::Person => reply::parse_person(&output.text),
            Answer::Naming => reply::parse_naming(&output.text).map(|()| Value::Null),
            Answer::Nothing => crate::pipeline::succeeded(output).map(|()| Value::Null),
        }
    }
}

pub fn pending() -> Command {
    Command::new("pending", &["pending", "--json"], Lane::Read, 60).answering(Answer::List)
}

pub fn brief(event: &BriefEvent, folder: &Path) -> Command {
    let arguments = brief::arguments(event, folder);
    let arguments: Vec<&str> = arguments.iter().map(String::as_str).collect();
    Command::new("brief", &arguments, Lane::Brief, 150)
}

pub fn notes_changed(folder: &str) -> Command {
    Command::new("notes", &["notes", folder], Lane::Write, 120).answering(Answer::Nothing)
}

pub fn index() -> Command {
    Command::new("index", &["index"], Lane::Write, 300).answering(Answer::Nothing)
}

pub fn live_transcription(folder: &str) -> Command {
    let name = "live: background transcription";
    Command::new(name, &["live", folder, "--transcribe"], Lane::LiveBackground, 120)
}

pub fn live_panel(folder: &str) -> Command {
    Command::new("live: panel", &["live", folder, "--mode", "panel"], Lane::LiveBackground, 120)
}

pub fn live_cards(folder: &str) -> Command {
    Command::new("live: cards", &["live", folder, "--cards"], Lane::LiveCards, 120)
}

pub fn live_segments(folder: &str, since: f64) -> Command {
    let since = format!("{:.1}", since.max(0.0));
    Command::new("live: segments", &["live", folder, "--segments", "--since", &since], Lane::LiveRead, 120)
}

struct Parameters<'a>(&'a Value);

impl<'a> Parameters<'a> {
    fn text(&self, key: &str) -> Option<&'a str> {
        self.0.get(key).and_then(Value::as_str).filter(|text| !text.is_empty())
    }

    fn number(&self, key: &str) -> Option<i64> {
        self.0.get(key).and_then(Value::as_i64)
    }

    fn plain(&self, key: &str) -> Option<&'a str> {
        self.text(key).filter(|text| !text.starts_with('-'))
    }
}

pub fn command(method: &str, parameters: &Value) -> Option<Command> {
    let given = Parameters(parameters);
    let (area, action) = method.split_once('.')?;
    match area {
        "meetings" => meetings(action, &given),
        "meeting" => meeting(action, &given),
        "ask" => ask(action, &given),
        "glossary" => glossary(action, &given),
        "settings" => settings(action, &given),
        "plugins" => plugins(action, &given),
        _ => None,
    }
}

fn meetings(action: &str, given: &Parameters) -> Option<Command> {
    let command = match action {
        "list" => {
            let count = given.number("count").unwrap_or(200).to_string();
            Command::new("list", &["list", "--json", "-n", &count], Lane::Read, 60)
        }
        "search" => Command::new("search", &["search", "--json", given.plain("query")?], Lane::Read, 60),
        "person" => {
            let request = reply::person_request(given.text("name")?);
            return Some(
                Command::new("person", &["mcp"], Lane::Read, 30).answering(Answer::Person).reading(request),
            );
        }
        _ => return None,
    };
    Some(command.answering(Answer::List))
}

fn meeting(action: &str, given: &Parameters) -> Option<Command> {
    let folder = given.plain("folder")?;
    match action {
        "task" => {
            let id = given.number("id")?.to_string();
            let done = given.0.get("done")?.as_bool()?.to_string();
            Some(Command::new("task", &["task", folder, &id, "--done", &done], Lane::After, 360))
        }
        "send" => send(folder, given),
        "deliver" => {
            let hook = given.number("hook").unwrap_or(0).to_string();
            let command = ["send", folder, "--plugin", given.plain("plugin")?, "--hook", &hook];
            Some(Command::new("send", &command, Lane::After, 180))
        }
        "email" => Some(Command::new("email", &["email", folder], Lane::After, 360)),
        "names" => {
            let names = given.0.get("names").filter(|names| names.is_object())?.to_string();
            let command = Command::new("name-voices", &["name-voices", folder, &names], Lane::After, 900);
            Some(command.answering(Answer::Naming))
        }
        "live" => {
            let mode = LIVE_MODES.into_iter().find(|mode| given.text("mode") == Some(mode))?;
            let command = Command::new(&format!("live {mode}"), &["live", folder], Lane::LiveQuery, 120);
            let command = command.with(&["--mode", mode]);
            Some(match given.text("question") {
                Some(question) if mode == "free" => {
                    command.with(&["--question", FROM_INPUT]).reading(capped(question))
                }
                _ => command,
            })
        }
        "segments" => {
            Some(live_segments(folder, given.0.get("since").and_then(Value::as_f64).unwrap_or(0.0)))
        }
        _ => None,
    }
}

fn send(folder: &str, given: &Parameters) -> Option<Command> {
    let ids: Vec<String> =
        given.0.get("ids")?.as_array()?.iter().filter_map(Value::as_i64).map(|id| id.to_string()).collect();
    let hook = given.number("hook").unwrap_or(0).to_string();
    let seconds = (ids.len().max(1) as u64 * SEND_TIME_PER_TASK).clamp(SHORTEST_SEND, LONGEST_SEND);
    let start = ["tasks", "send", folder, "--plugin", given.plain("plugin")?, "--hook", &hook];
    let command = Command::new("tasks send", &start, Lane::After, seconds);
    Some(if ids.is_empty() { command } else { command.with(&["--ids", &ids.join(",")]) })
}

fn ask(action: &str, given: &Parameters) -> Option<Command> {
    let session = given.plain("session")?;
    match action {
        "end" => Some(Command::new("ask", &["ask", "--end-session", session], Lane::Ask, 30)),
        "question" => {
            let command = Command::new("ask", &["ask"], Lane::Ask, 180);
            let command = match given.plain("folder") {
                Some(folder) => command.with(&["--folder", folder]),
                None => command,
            };
            let command = command.with(&["--session", session, FROM_INPUT]);
            Some(command.reading(capped(given.text("question")?)))
        }
        _ => None,
    }
}

fn capped(question: &str) -> String {
    question.chars().take(LONGEST_QUESTION).collect()
}

fn glossary(action: &str, given: &Parameters) -> Option<Command> {
    let command = Command::new("glossary", &["glossary", action], Lane::Read, 20);
    match action {
        "list" => Some(command),
        "add" | "remove" => Some(command.with(&[given.plain("term")?])),
        _ => None,
    }
}

fn settings(action: &str, given: &Parameters) -> Option<Command> {
    match action {
        "get" => Some(Command::new("settings get", &["settings", "get"], Lane::Read, 30)),
        "set" => {
            let value = given.0.get("value").unwrap_or(&Value::Null).to_string();
            Some(Command::new(
                "settings set",
                &["settings", "set", given.plain("key")?, &value],
                Lane::Read,
                30,
            ))
        }
        "secret" => {
            let command = ["settings", "secret", given.plain("provider")?];
            let command = Command::new("settings secret", &command, Lane::Read, 30);
            Some(with_secret(command, given.text("value")))
        }
        "test" => Some(Command::new("settings test-llm", &["settings", "test-llm"], Lane::Ask, 90)),
        "models" => {
            let command =
                Command::new("models", &["models", "--provider", given.plain("provider")?], Lane::Read, 30);
            Some(match given.plain("base_url") {
                Some(url) => command.with(&["--base-url", url]),
                None => command,
            })
        }
        "usage" => Some(Command::new("usage", &["usage", "--days", "30"], Lane::Read, 30)),
        "connections" => Some(Command::new("connections", &["connections"], Lane::Read, 30)),
        _ => None,
    }
}

fn with_secret(command: Command, value: Option<&str>) -> Command {
    match value {
        Some(value) => command.reading(format!("{value}\n")),
        None => command.with(&["--unset"]),
    }
}

fn plugins(action: &str, given: &Parameters) -> Option<Command> {
    let full = format!("plugins {action}");
    if matches!(action, "list" | "catalog") {
        return Some(Command::new(&full, &["plugins", action, "--json"], Lane::Read, 30));
    }
    let name = given.plain("name")?;
    let command = Command::new(&full, &["plugins", action, name], Lane::Read, 60);
    match action {
        "install" | "uninstall" | "disable" => Some(command),
        "enable" => Some(command.with(&["--hash", given.plain("hash")?])),
        "config" => Some(with_secret(command.with(&[given.plain("key")?]), given.text("value"))),
        _ => None,
    }
}

#[cfg(test)]
mod tests {
    use super::{Answer, LONGEST_QUESTION, Lane, command, live_segments, notes_changed};
    use serde_json::{Value, json};

    fn line(method: &str, parameters: &Value) -> String {
        command(method, parameters).map_or_else(|| "none".into(), |command| command.arguments.join(" "))
    }

    #[test]
    fn every_method_maps_to_its_command_line() {
        let cases = [
            ("meetings.list", json!({"count": 20}), "list --json -n 20"),
            ("meetings.search", json!({"query": "budget"}), "search --json budget"),
            ("meeting.task", json!({"folder": "/m", "id": 3, "done": true}), "task /m 3 --done true"),
            ("meeting.email", json!({"folder": "/m"}), "email /m"),
            (
                "meeting.names",
                json!({"folder": "/m", "names": {"A": "Dan"}}),
                r#"name-voices /m {"A":"Dan"}"#,
            ),
            ("meeting.live", json!({"folder": "/m", "mode": "five"}), "live /m --mode five"),
            (
                "meeting.live",
                json!({"folder": "/m", "mode": "free", "question": "Who?"}),
                "live /m --mode free --question -",
            ),
            ("meeting.segments", json!({"folder": "/m", "since": 12}), "live /m --segments --since 12.0"),
            (
                "meeting.send",
                json!({"folder": "/m", "plugin": "tasks", "hook": 1, "ids": [1, 2]}),
                "tasks send /m --plugin tasks --hook 1 --ids 1,2",
            ),
            ("ask.end", json!({"session": "s"}), "ask --end-session s"),
            (
                "ask.question",
                json!({"session": "s", "folder": "/m", "question": "-- what"}),
                "ask --folder /m --session s -",
            ),
            ("glossary.add", json!({"term": "Acme"}), "glossary add Acme"),
            ("settings.get", json!({}), "settings get"),
            ("settings.set", json!({"key": "me", "value": "Sam"}), r#"settings set me "Sam""#),
            (
                "meeting.deliver",
                json!({"folder": "/m", "plugin": "archive"}),
                "send /m --plugin archive --hook 0",
            ),
            ("settings.set", json!({"key": "my_email"}), "settings set my_email null"),
            ("settings.models", json!({"provider": "anthropic"}), "models --provider anthropic"),
            ("settings.usage", json!({}), "usage --days 30"),
            ("plugins.list", json!({}), "plugins list --json"),
            ("plugins.enable", json!({"name": "p", "hash": "h"}), "plugins enable p --hash h"),
            ("plugins.config", json!({"name": "p", "key": "K"}), "plugins config p K --unset"),
        ];
        for (method, parameters, expected) in cases {
            assert_eq!(line(method, &parameters), expected, "{method}");
        }
    }

    #[test]
    fn unknown_methods_and_missing_or_suspicious_values_are_refused() {
        for (method, parameters) in [
            ("doctor", json!({})),
            ("files.delete", json!({"folder": "/m"})),
            ("meeting.email", json!({})),
            ("meeting.email", json!({"folder": "--force"})),
            ("meeting.live", json!({"folder": "/m", "mode": "panel"})),
            ("plugins.test", json!({"name": "p"})),
            ("glossary.rename", json!({"term": "x"})),
        ] {
            assert_eq!(command(method, &parameters), None, "{method}");
        }
    }

    #[test]
    fn secrets_travel_by_standard_input() {
        let secret = command("settings.secret", &json!({"provider": "anthropic", "value": "k"})).unwrap();
        assert_eq!(secret.input.as_deref(), Some("k\n"));
        assert!(!secret.arguments.contains(&"k".to_owned()));
        let cleared = command("settings.secret", &json!({"provider": "anthropic"})).unwrap();
        assert!(cleared.input.is_none() && cleared.arguments.contains(&"--unset".to_owned()));
    }

    #[test]
    fn questions_travel_by_standard_input() {
        let live = json!({"folder": "/m", "mode": "free", "question": "Who?"});
        assert_eq!(command("meeting.live", &live).unwrap().input.as_deref(), Some("Who?"));
        let asked = json!({"session": "s", "question": "x".repeat(3000)});
        assert_eq!(command("ask.question", &asked).unwrap().input.unwrap().len(), LONGEST_QUESTION);
    }

    #[test]
    fn sending_many_tasks_has_more_time() {
        let limit = |count: i64| {
            let ids: Vec<i64> = (0..count).collect();
            command("meeting.send", &json!({"folder": "/m", "plugin": "p", "ids": ids}))
                .unwrap()
                .limit
                .as_secs()
        };
        assert_eq!((limit(0), limit(10), limit(1000)), (360, 1300, 3600));
    }

    #[test]
    fn each_command_knows_its_lane_and_its_answer() {
        assert_eq!(live_segments("/m", -3.0).arguments.last().unwrap(), "0.0");
        assert_eq!(live_segments("/m", 1.0).lane, Lane::LiveRead);
        assert_eq!(notes_changed("/m").answer, Answer::Nothing);
        let person = command("meetings.person", &json!({"name": "Dan"})).unwrap();
        assert_eq!((person.answer, person.lane), (Answer::Person, Lane::Read));
        assert!(person.input.unwrap().contains("\"Dan\""));
    }
}
