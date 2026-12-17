use std::collections::HashMap;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Mutex, MutexGuard, PoisonError};
use tacito_core::{log, phrase};
use tacito_engine::{Notification, Reach};
use zbus::blocking::Connection;
use zbus::blocking::fdo::DBusProxy;
use zbus::message::Message;
use zbus::zvariant::Value;

pub const SERVICE: &str = "org.freedesktop.Notifications";
const PATH: &str = "/org/freedesktop/Notifications";
const SERVER_DECIDES: i32 = -1;
const NEVER: i32 = 0;

pub struct Notices {
    connection: Option<Connection>,
    shown: Mutex<HashMap<String, u32>>,
    works: AtomicBool,
}

impl Notices {
    pub fn new(connection: Option<Connection>) -> Notices {
        let notices =
            Notices { connection, shown: Mutex::new(HashMap::new()), works: AtomicBool::new(false) };
        notices.look_for_service();
        notices
    }

    fn shown(&self) -> MutexGuard<'_, HashMap<String, u32>> {
        self.shown.lock().unwrap_or_else(PoisonError::into_inner)
    }

    pub fn look_for_service(&self) {
        let found =
            self.connection.as_ref().is_some_and(|connection| has_service(connection).unwrap_or(false));
        self.works.store(found, Ordering::Release);
    }

    pub fn reach(&self) -> Reach {
        if self.works.load(Ordering::Acquire) {
            return Reach::Works;
        }
        Reach::Missing(phrase!("This desktop shows no notifications; Tácito shows its own notices"))
    }

    pub fn show(&self, notification: &Notification) {
        match self.send(notification) {
            Ok(number) => {
                self.shown().insert(notification.id.clone(), number);
            }
            Err(error) => log!("notifications: {error}"),
        }
    }

    fn send(&self, notification: &Notification) -> zbus::Result<u32> {
        let Some(connection) = &self.connection else { return Ok(0) };
        let replaced = self.shown().get(&notification.id).copied().unwrap_or(0);
        let open = [("default".to_owned(), String::new())];
        let opens = notification.actions.iter().any(|(name, _)| name == "open");
        let actions: Vec<&str> = notification
            .actions
            .iter()
            .chain(open.iter().filter(|_| opens))
            .flat_map(|(name, label)| [name.as_str(), label.as_str()])
            .collect();
        let urgency: u8 = if notification.urgent { 2 } else { 1 };
        let hints: HashMap<&str, Value<'_>> =
            HashMap::from([("urgency", Value::from(urgency)), ("desktop-entry", Value::from("tacito"))]);
        let wait = if notification.urgent { NEVER } else { SERVER_DECIDES };
        let body = notification.body.replace('&', "&amp;").replace('<', "&lt;");
        let arguments = ("Tácito", replaced, "tacito", &notification.title, body, actions, hints, wait);
        connection.call_method(Some(SERVICE), PATH, Some(SERVICE), "Notify", &arguments)?.body().deserialize()
    }

    pub fn withdraw(&self, id: &str) {
        let number = self.shown().remove(id);
        if let Some((connection, number)) = self.connection.as_ref().zip(number) {
            let _ =
                connection.call_method(Some(SERVICE), PATH, Some(SERVICE), "CloseNotification", &(number,));
        }
    }

    pub fn answer(&self, member: &str, message: &Message) -> Option<(String, String)> {
        let (number, action) = match member {
            "ActionInvoked" => message.body().deserialize::<(u32, String)>().ok()?,
            "NotificationClosed" => {
                let (number, _) = message.body().deserialize::<(u32, u32)>().ok()?;
                self.shown().retain(|_, known| *known != number);
                return None;
            }
            _ => return None,
        };
        let id = self.shown().iter().find(|(_, known)| **known == number).map(|(id, _)| id.clone())?;
        Some((id, if action == "default" { "open".into() } else { action }))
    }
}

fn has_service(connection: &Connection) -> zbus::Result<bool> {
    let bus = DBusProxy::new(connection)?;
    let running = bus.name_has_owner(SERVICE.try_into()?)?;
    let offered =
        || bus.list_activatable_names().map(|names| names.iter().any(|name| name.as_str() == SERVICE));
    Ok(running || offered()?)
}
