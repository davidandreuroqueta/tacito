use tacito_core::reply;

#[test]
fn the_last_json_line_is_the_answer() {
    let output = "loading\n{\"ok\": false, \"error\": \"old\"}\n{\"ok\": true, \"n\": 2}\nbye\n";
    assert_eq!(reply::parse(output, 0).unwrap()["n"], 2);
    let failure = |output: &str, code| reply::parse(output, code).unwrap_err().english;
    assert_eq!(failure(r#"{"ok": false, "error": "no model"}"#, 1), "no model");
    assert_eq!(failure(r#"{"ok": false, "errors": [{"error": "a"}, {"error": "b"}]}"#, 1), "a; b");
    assert_eq!(failure(r#"{"ok": false}"#, 1), "the pipeline did not say why");
    assert_eq!(failure("", 3), "the pipeline finished with code 3 without answering");
    assert_eq!(failure("Traceback\n{broken", 1), "code 1: Traceback\n{broken");
    assert_eq!(failure(&format!("{}\u{e9}", "x".repeat(500)), 1).chars().count(), "code 1: ".len() + 200);
    assert_eq!(failure(&"x".repeat(2_000_001), 0), "output too long");
}

#[test]
fn a_translated_reason_is_shown_and_its_english_is_logged() {
    let output = r#"{"ok": false, "error": "translated", "error_en": "original"}"#;
    let failure = reply::parse(output, 1).unwrap_err();
    assert_eq!((failure.text.as_str(), failure.english.as_str()), ("translated", "original"));
}

#[test]
fn a_list_is_a_json_array() {
    assert_eq!(reply::parse_list("list", "[1, 2]", 0).unwrap().len(), 2);
    let failure = reply::parse_list("list", "{}", 2).unwrap_err();
    assert_eq!(failure.english, "list did not return a list (code 2)");
}

#[test]
fn naming_voices_fails_only_when_the_pipeline_says_so() {
    assert!(reply::parse_naming("x\n{\"state\": \"indexed\"}\n").is_ok());
    let failure = reply::parse_naming(r#"{"state": "error", "error": "locked"}"#).unwrap_err();
    assert_eq!(failure.english, "locked");
    assert_eq!(reply::parse_naming("").unwrap_err().english, "the pipeline did not answer");
}

#[test]
fn the_profile_of_a_person_comes_from_the_mcp_server() {
    let request = reply::person_request(&"D".repeat(400));
    assert_eq!(request.lines().count(), 2);
    assert!(request.contains(&"D".repeat(300)) && !request.contains(&"D".repeat(301)));
    let answer = r#"{"id": 1}
{"id": 2, "result": {"content": [{"text": "{\"name\": \"Dan\"}"}]}}"#;
    assert_eq!(reply::parse_person(answer).unwrap()["name"], "Dan");
    for (output, expected) in [
        ("{}", "the MCP did not answer"),
        (r#"{"id": 2, "error": {"message": "no tool"}}"#, "no tool"),
        (r#"{"id": 2, "error": {}}"#, "MCP error"),
        (r#"{"id": 2, "result": {}}"#, "MCP answer without text"),
        (r#"{"id": 2, "result": {"content": [{"text": "[]"}]}}"#, "profile in another format"),
        (r#"{"id": 2, "result": {"isError": true, "content": [{"text": "{\"error\": \"who\"}"}]}}"#, "who"),
        (r#"{"id": 2, "result": {"isError": true, "content": [{"text": "bad"}]}}"#, "bad"),
    ] {
        assert_eq!(reply::parse_person(output).unwrap_err().english, expected);
    }
}
