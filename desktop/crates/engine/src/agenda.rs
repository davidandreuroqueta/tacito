use crate::desktop::Secrets;
use crate::engine::Engine;
use chrono::{Days, Local, NaiveTime, TimeDelta};
use serde_json::{Value, json};
use std::collections::BTreeMap;
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::time::{Duration, Instant};
use tacito_calendar::{Collection, Credentials, Kind, Source, Window, discover, load};
use tacito_core::commands::Lane;
use tacito_core::events::{self, Event};
use tacito_core::l10n::Phrase;
use tacito_core::platform::Folders;
use tacito_core::{files, log, text};

const REFRESH: Duration = Duration::from_secs(15 * 60);
const STALE: Duration = Duration::from_secs(2 * 60);
const PAST: TimeDelta = TimeDelta::hours(6);
const MOST_UPCOMING: usize = 8;

pub struct Agenda {
    pub sources: Vec<Source>,
    pub events: Vec<Event>,
    pub problems: BTreeMap<String, String>,
    path: PathBuf,
    refreshed: Option<Instant>,
    loading: bool,
    loaded: BTreeMap<String, Vec<Event>>,
}

impl Agenda {
    pub fn open(folders: &Folders) -> Agenda {
        let path = folders.config.join("calendars.json");
        let stored: Value =
            std::fs::read(&path).ok().and_then(|data| serde_json::from_slice(&data).ok()).unwrap_or_default();
        let sources = stored.get("calendars").cloned().and_then(|list| serde_json::from_value(list).ok());
        Agenda {
            sources: sources.unwrap_or_default(),
            events: Vec::new(),
            problems: BTreeMap::new(),
            path,
            refreshed: None,
            loading: false,
            loaded: BTreeMap::new(),
        }
    }

    pub fn next_review(&self) -> Option<Instant> {
        let refreshed = self.refreshed.filter(|_| !self.sources.is_empty() && !self.loading)?;
        Some(refreshed + REFRESH)
    }

    fn save(&self) -> std::io::Result<()> {
        let data = serde_json::to_vec_pretty(&json!({"version": 1, "calendars": self.sources}))?;
        self.path.parent().map_or(Ok(()), files::create_private_folder)?;
        files::write_atomic(&self.path, &data)
    }

    pub fn upcoming(&self, ignored: &[String]) -> Vec<&Event> {
        let now = Local::now();
        let hidden = |event: &Event| {
            let calendar = event.calendar.to_lowercase();
            ignored.iter().any(|name| calendar.contains(&name.to_lowercase()))
        };
        let mut upcoming: Vec<&Event> =
            self.events.iter().filter(|event| event.end > now && !hidden(event)).collect();
        upcoming.sort_by_key(|event| event.start);
        upcoming.dedup_by(|one, other| one.title == other.title && one.start == other.start);
        upcoming.truncate(MOST_UPCOMING);
        upcoming
    }
}

fn window() -> Window {
    let now = Local::now();
    let end = now.date_naive().checked_add_days(Days::new(2)).map(|day| day.and_time(NaiveTime::MIN));
    let until = end.and_then(|end| end.and_local_timezone(Local).earliest());
    Window { since: now - PAST, until: until.unwrap_or(now + TimeDelta::days(2)) }
}

fn account(id: &str) -> String {
    format!("calendar-{id}")
}

fn read(source: &Source, secrets: &Arc<dyn Secrets>) -> Result<Vec<Event>, Phrase> {
    let secret = match source.kind {
        Kind::File => String::new(),
        Kind::Link | Kind::Account => secrets.read(&account(&source.id))?.unwrap_or_default(),
    };
    load(source, &secret, &window())
}

impl Engine {
    pub fn refresh_stale_calendars(&mut self) {
        if self.agenda.refreshed.is_none_or(|at| at.elapsed() > STALE) {
            self.refresh_calendars();
        }
    }

    pub fn review_agenda(&mut self) {
        if self.agenda.next_review().is_some_and(|at| at <= Instant::now()) {
            self.refresh_calendars();
        }
    }

    pub fn refresh_calendars(&mut self) {
        if self.agenda.loading || self.agenda.sources.is_empty() || !self.config.use_calendar {
            return;
        }
        self.agenda.loading = true;
        let (sources, secrets) = (self.agenda.sources.clone(), Arc::clone(&self.secrets));
        let read_all = move || -> Vec<(String, Result<Vec<Event>, Phrase>)> {
            sources.iter().map(|source| (source.id.clone(), read(source, &secrets))).collect()
        };
        self.work(Lane::Calendar, read_all, |engine, results| {
            engine.agenda.loading = false;
            engine.agenda.refreshed = Some(Instant::now());
            for (id, result) in results {
                engine.calendar_read(&id, result);
            }
            engine.events_changed();
        });
    }

    fn calendar_read(&mut self, id: &str, result: Result<Vec<Event>, Phrase>) {
        match result {
            Ok(events) => {
                self.agenda.problems.remove(id);
                self.agenda.loaded.insert(id.to_owned(), events);
            }
            Err(problem) => {
                log!("calendar: {}", problem.english);
                self.agenda.problems.insert(id.to_owned(), problem.text);
            }
        }
    }

    fn events_changed(&mut self) {
        let sources = &self.agenda.sources;
        self.agenda.loaded.retain(|id, _| sources.iter().any(|source| source.id == *id));
        self.agenda.events = self.agenda.loaded.values().flatten().cloned().collect();
        let agenda = events::agenda(&self.agenda.events, Local::now(), &self.config.ignored_calendars);
        let data = serde_json::to_vec(&agenda).unwrap_or_default();
        let path = self.folders.agenda_file();
        let parent = path.parent().map_or(Ok(()), files::create_private_folder);
        if let Err(error) = parent.and_then(|()| files::write_atomic(&path, &data)) {
            log!("agenda: cannot write today-agenda.json: {error}");
        }
    }

    pub fn add_calendar(
        &mut self,
        given: &Value,
        then: impl FnOnce(&mut Engine, Result<Value, Phrase>) + Send + 'static,
    ) {
        let Some((source, secret)) = requested(given) else {
            then(self, Err(Phrase::verbatim(text!("That address is not valid"))));
            return;
        };
        let secrets = Arc::clone(&self.secrets);
        let check = move || {
            let events = load(&source, &secret, &window())?;
            if source.kind != Kind::File {
                secrets.write(&account(&source.id), Some(&secret))?;
            }
            Ok((source, events))
        };
        self.work(Lane::Calendar, check, move |engine, checked: Result<(Source, Vec<Event>), Phrase>| {
            let added = checked.and_then(|(source, events)| engine.keep_calendar(source, events));
            then(engine, added.map(|()| Value::Null));
        });
    }

    fn keep_calendar(&mut self, source: Source, events: Vec<Event>) -> Result<(), Phrase> {
        log!("calendar: added ({:?})", source.kind);
        self.agenda.loaded.insert(source.id.clone(), events);
        self.agenda.sources.push(source);
        self.agenda.refreshed = Some(Instant::now());
        self.events_changed();
        self.agenda.save().map_err(|error| Phrase::verbatim(error.to_string()))
    }

    pub fn remove_calendar(&mut self, id: &str) {
        self.agenda.sources.retain(|source| source.id != id);
        self.agenda.problems.remove(id);
        if let Err(error) = self.agenda.save() {
            log!("calendar: not saved: {error}");
        }
        self.events_changed();
        let (secrets, account) = (Arc::clone(&self.secrets), account(id));
        self.work(
            Lane::Calendar,
            move || secrets.write(&account, None),
            |_, removed| {
                if let Err(problem) = removed {
                    log!("calendar: its secret was not removed: {}", problem.english);
                }
            },
        );
    }

    pub fn find_calendars(
        &mut self,
        given: &Value,
        then: impl FnOnce(&mut Engine, Result<Value, Phrase>) + Send + 'static,
    ) {
        let text = |key: &str| given.get(key).and_then(Value::as_str).unwrap_or_default().trim().to_owned();
        let (address, credentials) =
            (text("address"), Credentials { user: text("user"), password: text("secret") });
        let find = move || discover(&address, &credentials);
        self.work(Lane::Calendar, find, move |engine, found| {
            then(engine, found.map(|found| found.iter().map(collection).collect()));
        });
    }

    pub fn calendars_json(&self) -> Value {
        self.agenda
            .sources
            .iter()
            .map(|source| {
                json!({
                    "id": source.id,
                    "name": source.name,
                    "kind": source.kind,
                    "address": source.address,
                    "problem": self.agenda.problems.get(&source.id),
                })
            })
            .collect()
    }
}

fn collection(found: &Collection) -> Value {
    json!({"name": found.name, "address": found.address})
}

fn requested(given: &Value) -> Option<(Source, String)> {
    let text = |key: &str| given.get(key).and_then(Value::as_str).unwrap_or_default().trim().to_owned();
    let kind: Kind = serde_json::from_value(given.get("kind")?.clone()).ok()?;
    let (address, secret) = (text("address"), text("secret"));
    let wanted = if kind == Kind::Link { &secret } else { &address };
    if wanted.is_empty() {
        return None;
    }
    let name = Some(text("name")).filter(|name| !name.is_empty()).unwrap_or_else(|| match kind {
        Kind::File => {
            Path::new(&address).with_extension("").file_name().unwrap_or_default().to_string_lossy().into()
        }
        _ => text!("Calendar"),
    });
    let id = format!("{:x}", Local::now().timestamp_micros());
    let address = if kind == Kind::Link { String::new() } else { address };
    Some((Source { id, name, kind, user: text("user"), address }, secret))
}
