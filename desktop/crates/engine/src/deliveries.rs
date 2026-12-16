use crate::checks;
use crate::desktop::Notification;
use crate::engine::Engine;
use serde_json::{Value, json};
use std::path::{Path, PathBuf};
use tacito_core::process::Cancellation;
use tacito_core::{commands, log, phrase, text};

const PREFIX: &str = "finished:";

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
    pub fn announce_finished(&mut self, title: String, body: String, folder: &Path) {
        let command = commands::command("plugins.list", &json!({}));
        let command = command.filter(|_| {
            checks::notifications_work(&self.desktop.facts()) && self.pipeline_problem().is_none()
        });
        let Some(command) = command else {
            self.notify(&title, &body, None);
            return;
        };
        let id = format!("{PREFIX}{}", folder.display());
        self.ask_pipeline(command, Cancellation::default(), move |engine, listed| {
            let found = listed.map(|listed| deliveries(&listed)).unwrap_or_default();
            if found.is_empty() {
                engine.notify(&title, &body, None);
                return;
            }
            let action = |delivery: Delivery| {
                (format!("{}:{}", delivery.hook, delivery.plugin), text!("Send to %@", delivery.label))
            };
            let actions = found.into_iter().map(action).collect();
            engine.desktop.notify(&Notification { id, title, body, actions, urgent: false });
        });
    }

    pub fn deliver_from_notification(&mut self, id: &str, action: &str) -> bool {
        let Some(folder) = id.strip_prefix(PREFIX).map(PathBuf::from) else { return false };
        let Some((hook, plugin)) = action.split_once(':') else { return true };
        let given = json!({"folder": folder, "plugin": plugin, "hook": hook.parse::<i64>().unwrap_or(0)});
        let Some(command) = commands::command("meeting.deliver", &given) else { return true };
        log!("notification: send {} to {plugin}", tacito_core::files::name_of(&folder));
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
