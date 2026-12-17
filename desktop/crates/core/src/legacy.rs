use serde_json::{Map, Value, json};
use std::collections::BTreeMap;
use std::sync::LazyLock;

pub const META_VERSION: i64 = 3;
const LEGACY_META_VERSION: i64 = 2;
const ITEMS: &str = "[]";
const MAP_VALUES: &str = "{}";

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Kind {
    Meta,
    Transcript,
    Voices,
    VoiceLibrary,
    Notes,
    Summary,
    Brief,
    LiveAnswer,
    LivePanel,
    LiveCards,
    Config,
}

impl Kind {
    fn name(self) -> &'static str {
        match self {
            Kind::Meta => "meta",
            Kind::Transcript => "transcript",
            Kind::Voices => "voices",
            Kind::VoiceLibrary => "voice_library",
            Kind::Notes => "notes",
            Kind::Summary => "summary",
            Kind::Brief => "brief",
            Kind::LiveAnswer => "live_answer",
            Kind::LivePanel => "live_panel",
            Kind::LiveCards => "live_cards",
            Kind::Config => "config",
        }
    }
}

#[derive(Default)]
struct Table {
    rename: BTreeMap<String, String>,
    values: BTreeMap<String, BTreeMap<String, String>>,
}

static TABLES: LazyLock<BTreeMap<String, Table>> = LazyLock::new(|| {
    let document: Value = serde_json::from_str(include_str!("../../../../pipeline/tacito/legacy_keys.json"))
        .unwrap_or_default();
    let kinds = document.get("kinds").and_then(Value::as_object).cloned().unwrap_or_default();
    kinds.into_iter().map(|(kind, table)| (kind, parse_table(&table))).collect()
});

fn parse_table(table: &Value) -> Table {
    let values = table.get("values").and_then(Value::as_object).cloned().unwrap_or_default();
    Table {
        rename: text_map(table.get("rename")),
        values: values.iter().map(|(path, map)| (path.clone(), text_map(Some(map)))).collect(),
    }
}

fn text_map(value: Option<&Value>) -> BTreeMap<String, String> {
    let entries = value.and_then(Value::as_object).cloned().unwrap_or_default();
    entries.into_iter().filter_map(|(key, value)| Some((key, value.as_str()?.to_owned()))).collect()
}

pub fn read(kind: Kind, data: &[u8]) -> Option<Value> {
    serde_json::from_slice(data).ok().map(|document| upgrade(kind, document))
}

pub fn upgrade(kind: Kind, mut document: Value) -> Value {
    let Some(table) = TABLES.get(kind.name()) else { return document };
    for (path, mapping) in &table.values {
        let renamed = table.rename.get(path);
        edit(&mut document, &steps(path), "", table, &mut |parent, key| {
            for name in [Some(key), renamed.map(String::as_str)].into_iter().flatten() {
                let current = parent.get(name).and_then(Value::as_str).and_then(|old| mapping.get(old));
                if let Some(current) = current.cloned() {
                    parent.insert(name.to_owned(), Value::String(current));
                }
            }
        });
    }
    let mut paths: Vec<(&String, &String)> = table.rename.iter().collect();
    paths.sort_by_key(|(path, _)| std::cmp::Reverse(steps(path).len()));
    for (path, current) in paths {
        edit(&mut document, &steps(path), "", table, &mut |parent, key| {
            if let Some(value) = parent.remove(key) {
                parent.entry(current.clone()).or_insert(value);
            }
        });
    }
    finish(kind, &mut document);
    document
}

fn finish(kind: Kind, document: &mut Value) {
    let Some(fields) = document.as_object_mut() else { return };
    if kind == Kind::Meta && fields.get("version").and_then(Value::as_i64) == Some(LEGACY_META_VERSION) {
        fields.insert("version".into(), META_VERSION.into());
    }
    if kind == Kind::Summary
        && let Some(tasks) = fields.get_mut("tasks").and_then(Value::as_array_mut)
    {
        tasks.iter_mut().for_each(move_links);
    }
}

fn steps(path: &str) -> Vec<&str> {
    let mut found = Vec::new();
    for part in path.split('.') {
        let name = part.trim_end_matches(ITEMS);
        if !name.is_empty() {
            found.push(name);
        }
        found.extend(std::iter::repeat_n(ITEMS, (part.len() - name.len()) / ITEMS.len()));
    }
    found
}

fn edit(
    node: &mut Value,
    steps: &[&str],
    walked: &str,
    table: &Table,
    change: &mut dyn FnMut(&mut Map<String, Value>, &str),
) {
    let Some((step, rest)) = steps.split_first() else { return };
    if *step == ITEMS {
        let items = node.as_array_mut().map(Vec::as_mut_slice).unwrap_or_default();
        for item in items {
            edit(item, rest, &format!("{walked}{ITEMS}"), table, change);
        }
        return;
    }
    let Some(object) = node.as_object_mut() else { return };
    let path = if walked.is_empty() { (*step).to_owned() } else { format!("{walked}.{step}") };
    if rest.is_empty() {
        change(object, step);
    } else if *step == MAP_VALUES {
        object.values_mut().for_each(|value| edit(value, rest, &path, table, change));
    } else {
        for key in [Some(*step), table.rename.get(&path).map(String::as_str)].into_iter().flatten() {
            if let Some(value) = object.get_mut(key) {
                edit(value, rest, &path, table, change);
            }
        }
    }
}

fn move_links(item: &mut Value) {
    let Some(task) = item.as_object_mut() else { return };
    let reference = task.remove("linear");
    let url = task.remove("linear_url");
    if reference.is_none() && url.is_none() {
        return;
    }
    let mut link = Map::new();
    for (key, value) in [("ref", reference), ("url", url)] {
        if let Some(text) = value.as_ref().and_then(Value::as_str).filter(|text| !text.is_empty()) {
            link.insert(key.into(), text.into());
        }
    }
    let links = task.entry("links").or_insert_with(|| json!({}));
    if let Some(links) = links.as_object_mut()
        && !link.is_empty()
    {
        links.entry("linear").or_insert(Value::Object(link));
    }
}
