use crate::l10n::Phrase;
use crate::phrase;
use serde_json::Value;

const LONGEST_OUTPUT: usize = 2_000_000;
const TAIL: usize = 200;

pub fn parse(output: &str, code: i32) -> Result<Value, Phrase> {
    if output.len() > LONGEST_OUTPUT {
        return Err(phrase!("output too long"));
    }
    let answers = output.lines().rev().map(str::trim).filter(|line| line.starts_with('{'));
    let Some(answer) = answers.filter_map(|line| serde_json::from_str::<Value>(line).ok()).next() else {
        return Err(silence(output, code));
    };
    if answer.get("ok").and_then(Value::as_bool) == Some(true) { Ok(answer) } else { Err(reason(&answer)) }
}

pub fn parse_list(name: &str, output: &str, code: i32) -> Result<Vec<Value>, Phrase> {
    let short = output.len() <= LONGEST_OUTPUT;
    short
        .then(|| serde_json::from_str(output).ok())
        .flatten()
        .ok_or_else(|| phrase!("%@ did not return a list (code %d)", name, i64::from(code)))
}

pub fn parse_naming(output: &str) -> Result<(), Phrase> {
    let last = output.lines().rfind(|line| !line.trim().is_empty()).unwrap_or_default();
    let Ok(answer) = serde_json::from_str::<Value>(last) else {
        return Err(phrase!("the pipeline did not answer"));
    };
    if answer.get("state").and_then(Value::as_str) == Some("error") { Err(reason(&answer)) } else { Ok(()) }
}

fn silence(output: &str, code: i32) -> Phrase {
    let trimmed = output.trim();
    let start = trimmed.char_indices().rev().nth(TAIL - 1).map_or(0, |(index, _)| index);
    if trimmed.is_empty() {
        phrase!("the pipeline finished with code %d without answering", i64::from(code))
    } else {
        phrase!("code %d: %@", i64::from(code), &trimmed[start..])
    }
}

fn reason(answer: &Value) -> Phrase {
    if let Some(error) = answer.get("error").and_then(Value::as_str).filter(|error| !error.is_empty()) {
        let english = answer.get("error_en").and_then(Value::as_str).unwrap_or(error);
        return Phrase { text: error.into(), english: english.into() };
    }
    let errors = answer.get("errors").and_then(Value::as_array).map(Vec::as_slice).unwrap_or_default();
    let reasons: Vec<&str> =
        errors.iter().filter_map(|entry| entry.get("error").and_then(Value::as_str)).collect();
    if reasons.is_empty() {
        phrase!("the pipeline did not say why")
    } else {
        Phrase::verbatim(reasons.join("; "))
    }
}

pub fn person_request(name: &str) -> String {
    let name: String = name.chars().take(300).collect();
    let initialize = serde_json::json!({
        "jsonrpc": "2.0", "id": 1, "method": "initialize",
        "params": {
            "protocolVersion": "2025-06-18", "capabilities": {},
            "clientInfo": {"name": "tacito-app", "version": "1"},
        },
    });
    let call = serde_json::json!({
        "jsonrpc": "2.0", "id": 2, "method": "tools/call",
        "params": {"name": "person", "arguments": {"name": name}},
    });
    format!("{initialize}\n{call}\n")
}

pub fn parse_person(output: &str) -> Result<Value, Phrase> {
    let messages = output.lines().filter_map(|line| serde_json::from_str::<Value>(line).ok());
    let Some(message) = messages.into_iter().find(|message| message.get("id") == Some(&Value::from(2)))
    else {
        return Err(phrase!("the MCP did not answer"));
    };
    if let Some(error) = message.get("error") {
        let said = error.get("message").and_then(Value::as_str);
        return Err(said.map_or_else(|| phrase!("MCP error"), Phrase::verbatim));
    }
    let Some(text) = message.pointer("/result/content/0/text").and_then(Value::as_str) else {
        return Err(phrase!("MCP answer without text"));
    };
    let content = serde_json::from_str::<Value>(text).ok();
    if message.pointer("/result/isError") == Some(&Value::Bool(true)) {
        let said = content.as_ref().and_then(|content| content.get("error")).and_then(Value::as_str);
        return Err(Phrase::verbatim(said.unwrap_or(text)));
    }
    content.filter(Value::is_object).ok_or_else(|| phrase!("profile in another format"))
}
