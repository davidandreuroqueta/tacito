use crate::support::World;
use serde_json::json;
use std::fs;
use std::time::{Duration, Instant};
use tacito_core::background::TRANSCRIPTION_INTERVAL;
use tacito_engine::{Icon, MenuAction, Message};

const SCRIPT: &str = r#"
echo "$*" >> "$(dirname "$0")/calls"
case "$1" in
  process) echo '{"version": 3, "title": "Review", "state": "summarized"}' > "$2/meta.json" ;;
  pending) echo '[]' ;;
  list) echo '[{"folder": "/m/a", "title": "Review", "date": "2026-12-02T10:00:00"}]' ;;
  live) echo '{"ok": true, "mentions": [{"text": "Sam?"}], "cards": []}' ;;
  brief) echo '{"ok": true, "brief_md": "Hi", "goals": ["Dates"], "previous": []}' ;;
  fails) exit 3 ;;
  *) echo '{"ok": true}' ;;
esac
"#;

const STUBBORN: &str = r#"
case "$1" in
  process)
    trap 'sleep 0.3; echo stopped >> "$(dirname "$0")/calls"; exit 1' TERM
    echo ready >> "$(dirname "$0")/calls"
    while :; do sleep 0.05; done ;;
  *) echo '{"ok": true}' ;;
esac
"#;

fn calls(world: &World) -> String {
    fs::read_to_string(world.home.path().join("calls")).unwrap_or_default()
}

fn record(world: &mut World) {
    world.menu(MenuAction::Record { with_screen: Some(false) });
    world.until("capturing", |world| world.engine.active.as_ref().is_some_and(|active| active.capturing));
}

#[test]
fn a_finished_recording_is_processed_and_announced() {
    let mut world = World::with_pipeline(json!({}), Some(SCRIPT));
    world.engine.start(false);
    world.until("recent", |world| world.engine.recent[0]["title"] == "Review");
    record(&mut world);
    world.menu(MenuAction::Stop);
    world.until("processed", |world| {
        world.seen.borrow().notifications.iter().any(|notice| notice.title == "Transcript ready: Review")
    });
    let folder = world.meetings()[0].clone();
    assert!(calls(&world).contains(&format!("process {}", folder.display())));
    assert!(folder.join("pipeline.log").exists());
    let id = world.seen.borrow().notifications.last().unwrap().id.clone();
    world.engine.handle(Message::Notified { id, action: "default".into() });
    assert_eq!(world.seen.borrow().windows.last().unwrap().1["meeting"], json!(folder));
    assert_eq!(world.seen.borrow().tray.as_ref().unwrap().icon, Icon::Idle);
}

#[test]
fn the_panel_of_a_finished_recording_sends_it_and_indexes_its_project() {
    let hook = r#"{"event": "meeting.send", "label": "CRM", "index": 2}"#;
    let plugin = format!(r#"{{"name": "crm", "status": "enabled", "hooks": [{hook}]}}"#);
    let listed = format!(r#"{{"ok": true, "plugins": [{plugin}]}}"#);
    let script = SCRIPT.replace("  pending)", &format!("  plugins) echo '{listed}' ;;\n  pending)"));
    let mut world = World::with_pipeline(json!({}), Some(&script));
    record(&mut world);
    world.menu(MenuAction::Stop);
    world.until("announced", |world| world.notice().is_some());
    let shown = world.notice().unwrap();
    assert_eq!(shown["actions"], json!([{"id": "2:crm", "label": "Send to CRM"}]));
    let folder = shown["folder"].as_str().unwrap().to_owned();
    world.call("project.create", json!({"folder": folder, "name": "Acme"}));
    world.until("indexed", |world| calls(world).contains(&format!("notes {folder}")));
    world.call("notice.answer", json!({"id": shown["id"], "action": "2:crm"}));
    world.until("sent", |world| calls(world).contains(&format!("send {folder} --plugin crm --hook 2")));
    let seen = world.seen.borrow();
    assert!(seen.hidden.contains(&"notice".to_owned()));
    assert!(seen.withdrawn.contains(&shown["id"].as_str().unwrap().to_owned()));
}

#[test]
fn a_failed_meeting_keeps_its_reason() {
    let script = SCRIPT.replace("process) echo '{\"version\": 3, \"title\": \"Review\", \"state\": \"summarized\"}' > \"$2/meta.json\" ;;", "process) exit 4 ;;");
    let mut world = World::with_pipeline(json!({}), Some(&script));
    record(&mut world);
    world.menu(MenuAction::Stop);
    world.until("failed", |world| !world.engine.last_error.is_empty());
    assert!(world.engine.last_error.contains("code 4"), "{}", world.engine.last_error);
    world.call("window.ready", json!({"window": "main"}));
    world.call("error.dismiss", json!({}));
    assert!(world.engine.last_error.is_empty());
}

#[test]
fn live_work_runs_while_recording_and_reaches_the_notes() {
    let mut world = World::with_pipeline(json!({}), Some(SCRIPT));
    record(&mut world);
    world.call("window.ready", json!({"window": "notes"}));
    world.engine.tick(chrono::Local::now());
    world.engine.background = tacito_engine_background(&world);
    world.engine.tick(chrono::Local::now());
    world.until("mentions", |world| !world.events("live").is_empty());
    assert_eq!(world.events("live")[0]["mentions"][0]["text"], "Sam?");
    world.until("cards", |world| calls(world).contains("--cards"));
    world.menu(MenuAction::Discard);
    world.until("closed", |world| world.engine.active.is_none());
}

fn tacito_engine_background(world: &World) -> tacito_engine::Background {
    let folder = world.engine.active.as_ref().unwrap().folder.clone();
    let past = Instant::now().checked_sub(TRANSCRIPTION_INTERVAL + Duration::from_secs(1)).unwrap();
    tacito_engine::Background::started(&folder, past)
}

#[test]
fn window_requests_run_the_pipeline_and_report_back() {
    let mut world = World::with_pipeline(json!({}), Some(SCRIPT));
    world.call("window.ready", json!({"window": "main"}));
    assert_eq!(world.call("settings.get", json!({}))["ok"]["ok"], true);
    assert_eq!(world.call("meeting.task", json!({"folder": "/m", "id": 1, "done": true}))["ok"]["ok"], true);
    assert_eq!(world.events("meeting")[0]["folder"], "/m");
    assert!(calls(&world).contains("task /m 1 --done true"));
}

#[test]
fn without_the_pipeline_requests_say_how_to_fix_it() {
    let mut world = World::new(json!({}));
    world.call("window.ready", json!({"window": "main"}));
    let answer = world.call("settings.get", json!({}));
    assert!(answer["error"].as_str().unwrap().contains("Settings"), "{answer}");
    let setup = world.call("pipeline.setup", json!({}));
    assert!(setup.get("error").is_some());
}

#[test]
fn quitting_waits_for_the_pipeline_to_stop() {
    let mut world = World::with_pipeline(json!({}), Some(STUBBORN));
    record(&mut world);
    world.menu(MenuAction::Stop);
    world.until("processing", |world| calls(world).contains("ready"));
    world.menu(MenuAction::Quit);
    world.until("finished", |world| world.engine.finished);
    assert!(calls(&world).contains("stopped"));
    assert!(world.seen.borrow().closed);
}
