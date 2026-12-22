use crate::desktop::Notification;
use crate::engine::{Engine, NOTICE};
use serde_json::{Value, json};
use std::path::PathBuf;
use tacito_core::process::Cancellation;
use tacito_core::project::State;
use tacito_core::{commands, log, phrase, text};

const PREFIX: &str = "finished:";

pub struct Announced {
    folder: PathBuf,
    waiting: Option<Value>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
struct Delivery {
    plugin: String,
    hook: i64,
    label: String,
}

fn deliveries(listed: &Value) -> Vec<Delivery> {
    let plugins = listed.get("plugins").and_then(Value::as_array).into_iter().flatten();
    let mut found: Vec<Delivery> = plugins
        .filter(|plugin| plugin.get("status").and_then(Value::as_str) == Some("enabled"))
        .flat_map(|plugin| {
            let name = plugin.get("name").and_then(Value::as_str).unwrap_or_default();
            let hooks = plugin.get("hooks").and_then(Value::as_array).into_iter().flatten();
            hooks.filter(|hook| hook.get("event").and_then(Value::as_str) == Some("meeting.send")).map(
                move |hook| {
                    let label = hook.get("label").and_then(Value::as_str).filter(|label| !label.is_empty());
                    Delivery {
                        plugin: name.to_owned(),
                        hook: hook.get("index").and_then(Value::as_i64).unwrap_or_default(),
                        label: label.unwrap_or(name).to_owned(),
                    }
                },
            )
        })
        .collect();
    found.sort_by_key(|delivery| delivery.label.to_lowercase());
    found
}

impl Engine {
    pub fn announce_finished(&mut self, title: String, body: String, folder: PathBuf, project: State) {
        let Some(command) = commands::command("plugins.list", &json!({})) else { return };
        self.ask_pipeline(command, Cancellation::default(), move |engine, listed| {
            let found = listed.map(|listed| deliveries(&listed)).unwrap_or_default();
            let action = |delivery: Delivery| {
                (format!("{}:{}", delivery.hook, delivery.plugin), text!("Send to %@", delivery.label))
            };
            let actions = found.into_iter().map(action).collect();
            let id = format!("{PREFIX}{}", folder.display());
            let notification = Notification { id, title, body, actions, urgent: false };
            engine.show_finished(notification, folder, &project);
        });
    }

    fn show_finished(&mut self, mut notification: Notification, folder: PathBuf, project: &State) {
        let (panel, notifies) = self.panel_and_notification();
        if panel {
            let button = |(id, label): &(String, String)| json!({"id": id, "label": label});
            let notice = json!({
                "kind": "finished",
                "id": notification.id,
                "title": notification.title,
                "body": notification.body,
                "actions": notification.actions.iter().map(button).collect::<Vec<_>>(),
                "folder": folder,
                "project": project,
            });
            let waiting = self.announced.take().and_then(|announced| announced.waiting);
            self.announced = Some(Announced { folder, waiting });
            self.show(NOTICE, notice);
        }
        if notifies {
            if let Some(decision) = &project.decision {
                notification.body.push('\n');
                notification.body.push_str(&text!("Project: %@", decision.title()));
            }
            self.desktop.notify(&notification);
        }
    }

    pub fn show_notice(&mut self, notice: Value) {
        match &mut self.announced {
            Some(announced) => announced.waiting = Some(notice),
            None => self.show(NOTICE, notice),
        }
    }

    pub fn notice_closed(&mut self) {
        if let Some(notice) = self.announced.take().and_then(|announced| announced.waiting) {
            self.show(NOTICE, notice);
        }
    }

    pub fn deliver_finished(&mut self, id: &str, action: &str) -> bool {
        let Some(folder) = id.strip_prefix(PREFIX).map(PathBuf::from) else { return false };
        let Some((hook, plugin)) = action.split_once(':') else { return true };
        let given = json!({"folder": folder, "plugin": plugin, "hook": hook.parse::<i64>().unwrap_or(0)});
        let Some(command) = commands::command("meeting.deliver", &given) else { return true };
        log!("finished: send {} to {plugin}", tacito_core::files::name_of(&folder));
        self.desktop.withdraw(id);
        if self.announced.as_ref().is_some_and(|announced| announced.folder == folder) {
            self.desktop.hide_window(NOTICE);
        }
        let plugin = plugin.to_owned();
        self.ask_pipeline(command, Cancellation::default(), move |engine, sent| {
            engine.meeting_changed(&folder);
            if let Err(problem) = sent {
                let title = phrase!("Could not send to %@: %@", plugin, &problem);
                engine.notify(&title.text, "", None);
            }
        });
        true
    }
}

#[cfg(test)]
mod tests {
    use super::{Delivery, deliveries};
    use serde_json::json;

    #[test]
    fn only_enabled_plugins_that_send_meetings_are_offered() {
        let hook = |event: &str, label: &str| json!({"event": event, "label": label, "index": 1});
        let listed = json!({"plugins": [
            {"name": "share", "status": "enabled", "hooks": [hook("meeting.send", ""), hook("task.send", "x")]},
            {"name": "crm", "status": "enabled", "hooks": [hook("meeting.send", "CRM")]},
            {"name": "old", "status": "disabled", "hooks": [hook("meeting.send", "Old")]},
        ]});
        let delivery =
            |plugin: &str, label: &str| Delivery { plugin: plugin.into(), hook: 1, label: label.into() };
        assert_eq!(deliveries(&listed), [delivery("crm", "CRM"), delivery("share", "share")]);
        assert!(deliveries(&json!({})).is_empty());
    }
}
