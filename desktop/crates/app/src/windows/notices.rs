use std::collections::HashMap;
use std::path::Path;
use std::sync::mpsc::Sender;
use std::sync::{Mutex, MutexGuard, PoisonError};
use tacito_core::{log, phrase};
use tacito_engine::{Message, Notification, Reach};
use windows::Data::Xml::Dom::XmlDocument;
use windows::Foundation::TypedEventHandler;
use windows::UI::Notifications::{
    NotificationSetting, ToastActivatedEventArgs, ToastNotification, ToastNotificationManager, ToastNotifier,
};
use windows::Win32::UI::Shell::SetCurrentProcessExplicitAppUserModelID;
use windows::core::{HSTRING, IInspectable, Interface, Result};
use windows_registry::CURRENT_USER;

const APP: &str = "io.github.davidandreuroqueta.Tacito";
const OPEN: &str = "open";
const NOTHING: &str = "nothing";

pub struct Notices {
    engine: Sender<Message>,
    shown: Mutex<HashMap<String, ToastNotification>>,
}

fn introduce() -> Result<()> {
    unsafe { SetCurrentProcessExplicitAppUserModelID(&HSTRING::from(APP))? };
    let key = CURRENT_USER.create(format!(r"Software\Classes\AppUserModelId\{APP}"))?;
    key.set_string("DisplayName", "Tácito")?;
    let icon = std::env::current_exe().ok().and_then(|program| Some(program.parent()?.join("tacito.png")));
    if let Some(icon) = icon.as_deref().filter(|icon: &&Path| icon.is_file()) {
        key.set_string("IconUri", icon.display().to_string())?;
    }
    Ok(())
}

fn notifier() -> Result<ToastNotifier> {
    ToastNotificationManager::CreateToastNotifierWithId(&HSTRING::from(APP))
}

impl Notices {
    pub fn new(engine: &Sender<Message>) -> Notices {
        if let Err(error) = introduce() {
            log!("notifications: {error}");
        }
        Notices { engine: engine.clone(), shown: Mutex::new(HashMap::new()) }
    }

    fn shown(&self) -> MutexGuard<'_, HashMap<String, ToastNotification>> {
        self.shown.lock().unwrap_or_else(PoisonError::into_inner)
    }

    pub fn reach(&self) -> Reach {
        match notifier().and_then(|notifier| notifier.Setting()) {
            Ok(NotificationSetting::Enabled) => Reach::Works,
            _ => Reach::Missing(phrase!(
                "Notifications are off for Tácito in the settings of Windows; Tácito shows its own notices"
            )),
        }
    }

    pub fn show(&self, notification: &Notification) {
        self.withdraw(&notification.id);
        match self.send(notification) {
            Ok(toast) => drop(self.shown().insert(notification.id.clone(), toast)),
            Err(error) => log!("notifications: {error}"),
        }
    }

    fn send(&self, notification: &Notification) -> Result<ToastNotification> {
        let document = XmlDocument::new()?;
        document.LoadXml(&HSTRING::from(content(notification)))?;
        let toast = ToastNotification::CreateToastNotification(&document)?;
        let (engine, id) = (self.engine.clone(), notification.id.clone());
        let answered = move |_: windows::core::Ref<'_, ToastNotification>,
                             arguments: windows::core::Ref<'_, IInspectable>| {
            let arguments: ToastActivatedEventArgs = arguments.ok()?.cast()?;
            let action = arguments.Arguments()?.to_string_lossy();
            if action != NOTHING {
                let _ = engine.send(Message::Notified { id: id.clone(), action });
            }
            Ok(())
        };
        toast.Activated(&TypedEventHandler::new(answered))?;
        notifier()?.Show(&toast)?;
        Ok(toast)
    }

    pub fn withdraw(&self, id: &str) {
        let toast = self.shown().remove(id);
        if let Some(toast) = toast {
            let _ = notifier().and_then(|notifier| notifier.Hide(&toast));
        }
    }
}

fn escaped(text: &str) -> String {
    let mut safe = String::with_capacity(text.len());
    for letter in text.chars() {
        match letter {
            '&' => safe.push_str("&amp;"),
            '<' => safe.push_str("&lt;"),
            '>' => safe.push_str("&gt;"),
            '"' => safe.push_str("&quot;"),
            '\n' | '\t' => safe.push(letter),
            letter if letter.is_control() => {}
            letter => safe.push(letter),
        }
    }
    safe
}

fn content(notification: &Notification) -> String {
    let opens = notification.actions.iter().any(|(name, _)| name == OPEN);
    let launch = if opens { OPEN } else { NOTHING };
    let buttons: String = notification
        .actions
        .iter()
        .map(|(name, label)| {
            format!(r#"<action content="{}" arguments="{}"/>"#, escaped(label), escaped(name))
        })
        .collect();
    let insistence = if notification.urgent && !buttons.is_empty() { r#" scenario="reminder""# } else { "" };
    format!(
        r#"<toast launch="{launch}"{insistence}><visual><binding template="ToastGeneric"><text>{}</text><text>{}</text></binding></visual><actions>{buttons}</actions></toast>"#,
        escaped(&notification.title),
        escaped(&notification.body),
    )
}

#[cfg(test)]
mod tests {
    use super::content;
    use tacito_engine::Notification;
    use windows::Data::Xml::Dom::XmlDocument;
    use windows::core::HSTRING;

    #[test]
    fn the_notice_is_valid_xml_with_its_buttons() {
        let notice = Notification {
            id: "question".into(),
            title: "Budget <Q3> & \"plans\"".into(),
            body: "line\u{1}".into(),
            actions: vec![("record".into(), "Record".into()), ("open".into(), "Open".into())],
            urgent: true,
        };
        let text = content(&notice);
        assert!(text.contains(r#"launch="open" scenario="reminder""#) && text.contains("<text>line</text>"));
        let document = XmlDocument::new().unwrap();
        document.LoadXml(&HSTRING::from(text)).unwrap();
        assert_eq!(document.GetElementsByTagName(&"action".into()).unwrap().Length().unwrap(), 2);
        let quiet = Notification { urgent: false, actions: Vec::new(), ..notice };
        assert!(content(&quiet).starts_with(r#"<toast launch="nothing"><visual>"#));
    }

    #[test]
    fn a_click_on_the_text_is_not_taken_for_a_button() {
        let question = Notification {
            id: "question".into(),
            actions: ["record", "record_screen", "ignore"].map(|name| (name.into(), "Label".into())).into(),
            ..Notification::default()
        };
        assert_eq!(content(&question).matches(r#"launch="nothing""#).count(), 1);
        assert_eq!(content(&question).matches(r#"arguments="ignore""#).count(), 1);
    }
}
