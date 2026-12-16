use serde_json::{Map, Value};

#[derive(Debug, PartialEq)]
pub enum Order {
    Show { name: String, arguments: Value, place: Value, turn: u64 },
    Hide { name: String },
    Answer { id: u64, outcome: Result<Value, String> },
    Event(Value),
}

impl Order {
    pub fn read(line: &str) -> Option<Order> {
        let Value::Object(mut fields) = serde_json::from_str(line).ok()? else { return None };
        if let Some(Value::Object(window)) = fields.remove("window") {
            return Order::about_window(window);
        }
        if let Some(id) = fields.get("id").and_then(Value::as_u64) {
            let outcome = match fields.remove("error") {
                Some(Value::String(error)) => Err(error),
                _ => Ok(fields.remove("ok").unwrap_or_default()),
            };
            return Some(Order::Answer { id, outcome });
        }
        fields.get("event").is_some_and(Value::is_string).then_some(Order::Event(Value::Object(fields)))
    }

    fn about_window(mut window: Map<String, Value>) -> Option<Order> {
        if let Some(Value::String(name)) = window.remove("hide") {
            return Some(Order::Hide { name });
        }
        let Some(Value::String(name)) = window.remove("show") else { return None };
        let arguments = window.remove("arguments").unwrap_or_default();
        let turn = window.get("turn").and_then(Value::as_u64).unwrap_or_default();
        Some(Order::Show { name, arguments, place: window.remove("place").unwrap_or_default(), turn })
    }

    pub fn hides_when_sharing(&self) -> Option<bool> {
        let state = match self {
            Order::Event(message) if message["event"] == "state" => message.get("data")?,
            Order::Answer { outcome: Ok(answer), .. } => answer,
            _ => return None,
        };
        state.pointer("/preferences/hidden_when_sharing")?.as_bool()
    }
}

#[cfg(test)]
mod tests {
    use super::Order;
    use serde_json::{Value, json};

    #[test]
    fn a_window_is_shown_with_its_arguments_and_its_last_place() {
        let line = r#"{"window":{"show":"notes","arguments":{"a":1},"turn":7,"place":{"x":3}}}"#;
        let shown =
            Order::Show { name: "notes".into(), arguments: json!({"a": 1}), place: json!({"x": 3}), turn: 7 };
        assert_eq!(Order::read(line), Some(shown));
        assert_eq!(Order::read(r#"{"window":{"hide":"notes"}}"#), Some(Order::Hide { name: "notes".into() }));
    }

    #[test]
    fn an_answer_carries_a_value_or_a_problem() {
        assert_eq!(
            Order::read(r#"{"id":4,"ok":[1]}"#),
            Some(Order::Answer { id: 4, outcome: Ok(json!([1])) })
        );
        assert_eq!(Order::read(r#"{"id":4}"#), Some(Order::Answer { id: 4, outcome: Ok(Value::Null) }));
        assert_eq!(
            Order::read(r#"{"id":4,"error":"no"}"#),
            Some(Order::Answer { id: 4, outcome: Err("no".into()) })
        );
    }

    #[test]
    fn what_is_not_an_order_is_ignored() {
        for line in ["", "[]", "{", r#"{"event":3}"#, r#"{"window":{}}"#, r#"{"other":1}"#] {
            assert_eq!(Order::read(line), None, "{line}");
        }
    }

    #[test]
    fn the_state_says_whether_the_notes_hide_when_sharing() {
        let read = |line: &str| Order::read(line).and_then(|order| order.hides_when_sharing());
        let state = r#"{"preferences":{"hidden_when_sharing":false}}"#;
        assert_eq!(read(&format!(r#"{{"event":"state","data":{state}}}"#)), Some(false));
        assert_eq!(read(&format!(r#"{{"id":1,"ok":{state}}}"#)), Some(false));
        assert_eq!(read(&format!(r#"{{"event":"recent","data":{state}}}"#)), None);
        assert_eq!(read(r#"{"window":{"hide":"notes"}}"#), None);
    }
}
