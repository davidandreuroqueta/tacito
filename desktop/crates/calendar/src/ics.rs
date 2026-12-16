#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Property {
    pub name: String,
    pub parameters: Vec<(String, String)>,
    pub value: String,
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Component {
    pub properties: Vec<Property>,
}

#[derive(Debug, Default)]
pub struct Document {
    pub name: Option<String>,
    pub events: Vec<Component>,
}

impl Property {
    pub fn parameter(&self, name: &str) -> Option<&str> {
        self.parameters.iter().find(|(key, _)| key == name).map(|(_, value)| value.as_str())
    }

    pub fn text(&self) -> String {
        let mut text = String::with_capacity(self.value.len());
        let mut letters = self.value.chars();
        while let Some(letter) = letters.next() {
            match letter {
                '\\' => match letters.next() {
                    Some('n' | 'N') => text.push('\n'),
                    Some(escaped) => text.push(escaped),
                    None => {}
                },
                other => text.push(other),
            }
        }
        text
    }
}

impl Component {
    pub fn all<'a>(&'a self, name: &'a str) -> impl Iterator<Item = &'a Property> {
        self.properties.iter().filter(move |property| property.name == name)
    }

    pub fn get(&self, name: &str) -> Option<&Property> {
        self.properties.iter().find(|property| property.name == name)
    }

    pub fn text(&self, name: &str) -> Option<String> {
        self.get(name).map(|property| property.text().trim().to_owned()).filter(|text| !text.is_empty())
    }
}

pub fn read(text: &str) -> Document {
    let mut document = Document::default();
    let mut nesting: Vec<String> = Vec::new();
    let mut event = Component::default();
    for property in unfold(text).iter().filter_map(|line| parse(line)) {
        match property.name.as_str() {
            "BEGIN" => nesting.push(property.value.to_uppercase()),
            "END" => {
                if nesting.pop().as_deref() == Some("VEVENT") {
                    document.events.push(std::mem::take(&mut event));
                }
            }
            _ => match nesting.last().map(String::as_str) {
                Some("VEVENT") => event.properties.push(property),
                Some("VCALENDAR") if property.name == "X-WR-CALNAME" => document.name = Some(property.text()),
                _ => {}
            },
        }
    }
    document
}

fn unfold(text: &str) -> Vec<String> {
    let mut lines: Vec<String> = Vec::new();
    for line in text.lines() {
        match (line.strip_prefix([' ', '\t']), lines.last_mut()) {
            (Some(rest), Some(last)) => last.push_str(rest),
            _ => lines.push(line.to_owned()),
        }
    }
    lines
}

fn parse(line: &str) -> Option<Property> {
    let mut quoted = false;
    let colon = line.find(|letter| {
        quoted ^= letter == '"';
        letter == ':' && !quoted
    })?;
    let mut parts = split_unquoted(&line[..colon]).into_iter();
    let name = parts.next()?.to_uppercase();
    let parameters = parts
        .filter_map(|part| {
            let (key, value) = part.split_once('=')?;
            Some((key.to_uppercase(), value.trim_matches('"').to_owned()))
        })
        .collect();
    Some(Property { name, parameters, value: line[colon + 1..].to_owned() })
}

fn split_unquoted(text: &str) -> Vec<&str> {
    let mut quoted = false;
    text.split(|letter| {
        quoted ^= letter == '"';
        letter == ';' && !quoted
    })
    .collect()
}

#[cfg(test)]
mod tests {
    use super::read;

    const TEXT: &str = "BEGIN:VCALENDAR\r\nX-WR-CALNAME:Team\\, all\r\nBEGIN:VTIMEZONE\r\nTZID:X\r\nEND:VTIMEZONE\r\nBEGIN:VEVENT\r\nSUMMARY:Weekly\r\n  sync\r\nATTENDEE;CN=\"Doe; Jane: PM\";PARTSTAT=ACCEPTED:mailto:jane@example.com\r\nDESCRIPTION:One\\nTwo\\; three\\\\\r\nBEGIN:VALARM\r\nSUMMARY:Alarm\r\nEND:VALARM\r\nnonsense\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n";

    #[test]
    fn lines_are_unfolded_and_quoted_parameters_respected() {
        let document = read(TEXT);
        assert_eq!(document.name.as_deref(), Some("Team, all"));
        assert_eq!(document.events.len(), 1);
        let event = &document.events[0];
        assert_eq!(event.text("SUMMARY").as_deref(), Some("Weekly sync"));
        assert_eq!(event.all("SUMMARY").count(), 1);
        let attendee = event.get("ATTENDEE").unwrap();
        assert_eq!(attendee.parameter("CN"), Some("Doe; Jane: PM"));
        assert_eq!(attendee.value, "mailto:jane@example.com");
        assert_eq!(event.text("DESCRIPTION").as_deref(), Some("One\nTwo; three\\"));
        assert_eq!(event.text("LOCATION"), None);
    }

    #[test]
    fn a_text_that_is_not_a_calendar_has_no_events() {
        assert!(read("<html>login: please</html>").events.is_empty());
    }
}
