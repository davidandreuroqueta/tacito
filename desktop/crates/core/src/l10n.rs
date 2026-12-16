use serde_json::{Map, Value};
use std::fmt::{self, Display};
use std::sync::{LazyLock, RwLock};

static STRINGS: LazyLock<Value> = LazyLock::new(|| {
    serde_json::from_str(include_str!(concat!(env!("OUT_DIR"), "/strings.json"))).unwrap_or(Value::Null)
});

static LANGUAGE: RwLock<Option<Language>> = RwLock::new(None);

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Language {
    English,
    Spanish,
}

impl Language {
    pub fn code(self) -> &'static str {
        match self {
            Language::English => "en",
            Language::Spanish => "es",
        }
    }

    pub fn from_tag(tag: &str) -> Language {
        if tag.to_lowercase().starts_with("es") { Language::Spanish } else { Language::English }
    }

    pub fn of_the_system() -> Language {
        sys_locale::get_locale().map_or(Language::English, |tag| Language::from_tag(&tag))
    }
}

pub fn set_language(language: Language) {
    if let Ok(mut chosen) = LANGUAGE.write() {
        *chosen = Some(language);
    }
}

pub fn language() -> Language {
    if let Some(language) = LANGUAGE.read().ok().and_then(|chosen| *chosen) {
        return language;
    }
    let language = Language::of_the_system();
    set_language(language);
    language
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Phrase {
    pub text: String,
    pub english: String,
}

impl Phrase {
    pub fn verbatim(text: impl Into<String>) -> Phrase {
        let text = text.into();
        Phrase { english: text.clone(), text }
    }

    pub fn new(key: &str, arguments: &[Argument]) -> Phrase {
        let local: Vec<&str> = arguments.iter().map(|argument| argument.text.as_str()).collect();
        let english: Vec<&str> = arguments.iter().map(|argument| argument.english.as_str()).collect();
        Phrase {
            text: fill(&lookup(key, language(), count_in(arguments)), &local),
            english: fill(&lookup(key, Language::English, count_in(arguments)), &english),
        }
    }

    pub fn followed_by(mut self, next: Phrase) -> Phrase {
        self.text.push_str(&next.text);
        self.english.push_str(&next.english);
        self
    }
}

impl Display for Phrase {
    fn fmt(&self, formatter: &mut fmt::Formatter<'_>) -> fmt::Result {
        formatter.write_str(&self.text)
    }
}

#[derive(Clone, Debug)]
pub struct Argument {
    text: String,
    english: String,
    count: Option<i64>,
}

impl From<&str> for Argument {
    fn from(text: &str) -> Argument {
        Argument { text: text.into(), english: text.into(), count: None }
    }
}

impl From<String> for Argument {
    fn from(text: String) -> Argument {
        Argument { english: text.clone(), text, count: None }
    }
}

impl From<&String> for Argument {
    fn from(text: &String) -> Argument {
        Argument::from(text.as_str())
    }
}

impl From<i64> for Argument {
    fn from(number: i64) -> Argument {
        Argument { text: number.to_string(), english: number.to_string(), count: Some(number) }
    }
}

impl From<&Phrase> for Argument {
    fn from(phrase: &Phrase) -> Argument {
        Argument { text: phrase.text.clone(), english: phrase.english.clone(), count: None }
    }
}

fn count_in(arguments: &[Argument]) -> Option<i64> {
    arguments.iter().find_map(|argument| argument.count)
}

pub fn text(key: &str) -> String {
    lookup(key, language(), None)
}

#[macro_export]
macro_rules! phrase {
    ($key:expr $(, $argument:expr)* $(,)?) => {
        $crate::l10n::Phrase::new($key, &[$($crate::l10n::Argument::from($argument)),*])
    };
}

#[macro_export]
macro_rules! text {
    ($key:expr $(, $argument:expr)* $(,)?) => {
        $crate::phrase!($key $(, $argument)*).text
    };
}

fn lookup(key: &str, language: Language, count: Option<i64>) -> String {
    let found = STRINGS.get(language.code()).and_then(Value::as_object).and_then(|table| table.get(key));
    match found {
        Some(Value::String(text)) => text.clone(),
        Some(Value::Object(forms)) => plural(forms, count).unwrap_or(key).to_owned(),
        _ => key.to_owned(),
    }
}

fn plural(forms: &Map<String, Value>, count: Option<i64>) -> Option<&str> {
    let form = if count == Some(1) { "one" } else { "other" };
    forms.get(form).or_else(|| forms.get("other")).and_then(Value::as_str)
}

fn fill(format: &str, arguments: &[&str]) -> String {
    let mut filled = String::with_capacity(format.len());
    let mut rest = format;
    let mut next = 0;
    while let Some(position) = rest.find('%') {
        filled.push_str(&rest[..position]);
        rest = &rest[position + 1..];
        if let Some(after) = rest.strip_prefix('%') {
            filled.push('%');
            rest = after;
            continue;
        }
        let (index, after) = explicit_index(rest);
        let Some(after) = ["@", "lld", "ld", "d"].iter().find_map(|kind| after.strip_prefix(kind)) else {
            filled.push('%');
            continue;
        };
        filled.push_str(arguments.get(index.unwrap_or(next)).copied().unwrap_or_default());
        next += 1;
        rest = after;
    }
    filled.push_str(rest);
    filled
}

fn explicit_index(text: &str) -> (Option<usize>, &str) {
    let digits = text.chars().take_while(char::is_ascii_digit).count();
    match (text[..digits].parse::<usize>(), text[digits..].strip_prefix('$')) {
        (Ok(position), Some(after)) if position > 0 => (Some(position - 1), after),
        _ => (None, text),
    }
}

#[cfg(test)]
mod tests {
    use super::{Argument, Language, fill, lookup};

    #[test]
    fn placeholders_are_filled_in_order_or_by_position() {
        assert_eq!(fill("%@ has %lld %%", &["Disk", "3"]), "Disk has 3 %");
        assert_eq!(fill("%2$@ before %1$@", &["one", "two"]), "two before one");
        assert_eq!(fill("100 % sure", &[]), "100 % sure");
    }

    #[test]
    fn a_string_is_read_from_the_catalog_of_its_language() {
        assert_eq!(lookup("Notes", Language::Spanish, None), "Notas");
        assert_eq!(lookup("Notes", Language::English, None), "Notes");
        assert_eq!(lookup("Not in the catalog", Language::Spanish, None), "Not in the catalog");
    }

    #[test]
    fn plurals_follow_the_first_number() {
        assert_eq!(lookup("%lld meetings", Language::English, Some(1)), "%lld meeting");
        assert_eq!(lookup("%lld meetings", Language::English, Some(2)), "%lld meetings");
        assert_eq!(Argument::from(4).text, "4");
    }

    #[test]
    fn a_language_tag_picks_spanish_or_english() {
        assert_eq!(Language::from_tag("es-ES"), Language::Spanish);
        assert_eq!(Language::from_tag("de_DE.UTF-8"), Language::English);
    }
}
