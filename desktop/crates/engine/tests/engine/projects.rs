use crate::recording::event;
use crate::support::World;
use chrono::Local;
use serde_json::{Value, json};
use std::path::{Path, PathBuf};
use tacito_engine::{MenuAction, Message};

fn record(world: &mut World) -> PathBuf {
    world.menu(MenuAction::Record { with_screen: Some(false) });
    world.until("capturing", |world| world.engine.active.as_ref().is_some_and(|active| active.capturing));
    world.engine.active.as_ref().unwrap().folder.clone()
}

fn finish(world: &mut World) -> PathBuf {
    let folder = record(world);
    stop(world);
    folder
}

fn stop(world: &mut World) {
    world.menu(MenuAction::Stop);
    world.until("closed", |world| world.engine.active.is_none() && !world.engine.stopping());
}

fn project_of(world: &World, folder: &Path) -> (Value, Value) {
    let meta = world.meta(folder);
    (meta["project"].clone(), meta["project_source"].clone())
}

#[test]
fn a_finished_recording_asks_for_its_project() {
    let mut world = World::new(json!({}));
    let folder = finish(&mut world);
    let shown = world.notice().unwrap();
    assert_eq!((&shown["kind"], &shown["folder"]), (&json!("finished"), &json!(folder)));
    assert_eq!(shown["project"], json!({"decision": null, "names": [], "reason": null}));
    assert!(world.meta(&folder).get("project_source").is_none());
    let created = world.call("project.create", json!({"folder": folder, "name": " Acme "}))["ok"].clone();
    let decision = json!({"project": "Acme", "source": "you"});
    assert_eq!(created, json!({"decision": decision, "names": ["Acme"], "reason": null}));
    assert_eq!(world.events("project"), [json!({"folder": folder, "project": created})]);
    assert_eq!(project_of(&world, &folder), (json!("Acme"), json!("you")));
    assert_eq!(world.call("meeting.read", json!({"folder": folder}))["ok"]["project"], decision);
    let none = world.call("project.choose", json!({"folder": folder, "project": null}))["ok"].clone();
    assert_eq!(none["decision"], json!({"project": null, "source": "you"}));
    assert_eq!(project_of(&world, &folder), (Value::Null, json!("you")));
    assert_eq!(world.call("project.names", json!({"folder": folder}))["ok"], json!(["Acme"]));
}

#[test]
fn a_project_that_cannot_be_saved_is_explained() {
    let mut world = World::new(json!({}));
    let folder = finish(&mut world);
    let unnamed = world.call("project.create", json!({"folder": folder, "name": "  "}));
    assert_eq!(unnamed["error"], "I could not save the project: The project needs a name");
    let missing = json!({"folder": world.home.path().join("gone"), "project": "Acme"});
    let refused = world.call("project.choose", missing);
    assert!(refused["error"].as_str().unwrap().starts_with("I could not save the project: "), "{refused}");
    assert!(world.events("project").is_empty());
}

#[test]
fn a_calendar_series_is_suggested_and_then_filed_without_asking() {
    let mut world = World::new(json!({}));
    world.engine.agenda.events = vec![event("weekly", "Weekly sync", -1)];
    for source in [Value::Null, json!("suggested"), json!("suggested"), json!("auto")] {
        let folder = finish(&mut world);
        assert_eq!(world.meta(&folder).get("project_source").cloned().unwrap_or_default(), source);
        if source != "auto" {
            world.call("project.choose", json!({"folder": folder, "project": "Acme"}));
        }
    }
    let shown = world.notice().unwrap();
    let decision = json!({"project": "Acme", "source": "auto"});
    assert_eq!(shown["project"], json!({"decision": decision, "names": ["Acme"], "reason": "series"}));
    assert!(!shown["body"].as_str().unwrap().contains("Acme"));
    let seen = world.seen.borrow();
    assert!(seen.notifications.last().unwrap().body.ends_with("\nProject: Acme"));
}

#[test]
fn a_project_chosen_while_recording_is_kept() {
    let mut world = World::new(json!({}));
    let folder = record(&mut world);
    world.call("window.ready", json!({"window": "main"}));
    world.call("project.choose", json!({"folder": folder, "project": "Acme"}));
    stop(&mut world);
    assert_eq!(project_of(&world, &folder), (json!("Acme"), json!("you")));
    let shown = world.notice().unwrap();
    assert_eq!(shown["project"]["decision"], json!({"project": "Acme", "source": "you"}));
}

#[test]
fn with_notifications_alone_no_panel_opens() {
    let mut world = World::new(json!({"prompt": "notification"}));
    finish(&mut world);
    assert!(world.notice().is_none());
    let seen = world.seen.borrow();
    let finished = seen.notifications.last().unwrap();
    assert!(finished.title.starts_with("Recording finished: ") && !finished.body.contains("Project"));
}

#[test]
fn a_notice_waits_until_the_panel_of_the_finished_recording_closes() {
    let mut world = World::new(json!({}));
    world.seen.borrow_mut().notifications_missing = true;
    finish(&mut world);
    world.engine.notify("Older", "", None);
    world.engine.notify("Newer", "", None);
    assert_eq!(world.notice().unwrap()["kind"], "finished");
    let closed = json!({"method": "window.closed", "params": {"window": "notice", "turn": 1}});
    world.engine.handle(Message::Window(closed));
    assert_eq!(world.notice().unwrap()["title"], "Newer");
    world.engine.notify("Next", "", None);
    assert_eq!(world.notice().unwrap()["title"], "Next");
}

#[test]
fn opening_a_notice_leaves_the_question_on_the_screen() {
    let apps = json!([{"name": "Zoom", "bundles": ["zoom"]}]);
    let mut world = World::new(json!({"detect_after_s": 0, "apps": apps}));
    world.seen.borrow_mut().notifications_missing = true;
    world.microphone(&["zoom"]);
    world.engine.tick(Local::now());
    assert_eq!(world.seen.borrow().windows, [("prompt".to_owned(), json!({"kind": "question"}))]);
    world.engine.notify("Transcript ready", "", Some("/meeting"));
    let id = world.notice().unwrap()["id"].clone();
    world.call("notice.answer", json!({"id": id, "action": "open"}));
    let seen = world.seen.borrow();
    assert_eq!(seen.windows.last().unwrap().1["meeting"], "/meeting");
    assert!(seen.hidden.is_empty());
}
