use std::collections::HashMap;
use std::fs;
use std::sync::atomic::{AtomicU32, Ordering};
use std::sync::mpsc::Sender;
use tacito_core::l10n::Phrase;
use tacito_core::{log, phrase};
use tacito_engine::{Message, Reach};
use zbus::MatchRule;
use zbus::blocking::{Connection, MessageIterator, Proxy};
use zbus::message::Type;
use zbus::zvariant::{ObjectPath, OwnedObjectPath, OwnedValue, Value};

const SERVICE: &str = "org.freedesktop.portal.Desktop";
const PATH: &str = "/org/freedesktop/portal/desktop";
const SHORTCUTS: &str = "org.freedesktop.portal.GlobalShortcuts";
const DARK: u32 = 1;
const NOTES: &str = "notes";
static REQUESTS: AtomicU32 = AtomicU32::new(0);

type Options<'a> = HashMap<&'a str, Value<'a>>;
type Results = HashMap<String, OwnedValue>;

pub fn prefers_dark(connection: &Connection) -> zbus::Result<bool> {
    let settings = Proxy::new(connection, SERVICE, PATH, "org.freedesktop.portal.Settings")?;
    let scheme: OwnedValue = settings.call("ReadOne", &("org.freedesktop.appearance", "color-scheme"))?;
    Ok(u32::try_from(scheme).is_ok_and(|scheme| scheme == DARK))
}

fn request(
    connection: &Connection,
    call: impl FnOnce(&str) -> zbus::Result<OwnedObjectPath>,
) -> zbus::Result<Option<Results>> {
    let token = format!("tacito{}", REQUESTS.fetch_add(1, Ordering::Relaxed));
    let sender =
        connection.unique_name().map(|name| name.as_str()[1..].replace('.', "_")).unwrap_or_default();
    let path = format!("{PATH}/request/{sender}/{token}");
    let rule = MatchRule::builder()
        .msg_type(Type::Signal)
        .interface("org.freedesktop.portal.Request")?
        .member("Response")?
        .path(path)?
        .build();
    let mut answers = MessageIterator::for_match_rule(rule, connection, Some(1))?;
    call(&token)?;
    let Some(answer) = answers.next() else { return Ok(None) };
    let (code, results): (u32, Results) = answer?.body().deserialize()?;
    Ok((code == 0).then_some(results))
}

pub fn screenshot(connection: &Connection) -> Result<Vec<u8>, Phrase> {
    let taken = request(connection, |token| {
        let options: Options<'_> =
            HashMap::from([("handle_token", Value::from(token)), ("interactive", Value::from(true))]);
        Proxy::new(connection, SERVICE, PATH, "org.freedesktop.portal.Screenshot")?
            .call("Screenshot", &("", options))
    });
    let taken =
        taken.map_err(|error| phrase!("The desktop could not take the screenshot: %@", error.to_string()))?;
    let Some(results) = taken else { return Ok(Vec::new()) };
    let address = results.get("uri").and_then(|uri| uri.downcast_ref::<String>().ok()).unwrap_or_default();
    let path = local_path(&address);
    let image = fs::read(&path)
        .map_err(|error| phrase!("The desktop could not take the screenshot: %@", error.to_string()))?;
    let _ = fs::remove_file(&path);
    Ok(image)
}

fn local_path(address: &str) -> String {
    let encoded = address.strip_prefix("file://").unwrap_or(address).as_bytes();
    let mut bytes = Vec::with_capacity(encoded.len());
    let mut index = 0;
    while index < encoded.len() {
        let code = encoded.get(index + 1..index + 3).and_then(|pair| std::str::from_utf8(pair).ok());
        match code.and_then(|pair| u8::from_str_radix(pair, 16).ok()).filter(|_| encoded[index] == b'%') {
            Some(byte) => {
                bytes.push(byte);
                index += 3;
            }
            None => {
                bytes.push(encoded[index]);
                index += 1;
            }
        }
    }
    String::from_utf8_lossy(&bytes).into_owned()
}

pub fn bind_shortcut(connection: &Connection, engine: &Sender<Message>) -> Reach {
    let missing = || {
        Reach::Missing(phrase!(
            "This desktop offers no global shortcuts. In the keyboard settings of the system, assign one to the command %@",
            "tacito --notes"
        ))
    };
    match try_bind(connection, engine) {
        Ok(true) => Reach::Works,
        Ok(false) => missing(),
        Err(error) => {
            log!("shortcut: the portal offers none: {error}");
            missing()
        }
    }
}

fn try_bind(connection: &Connection, engine: &Sender<Message>) -> zbus::Result<bool> {
    let nothing: Options<'_> = HashMap::new();
    let registry = "org.freedesktop.host.portal.Registry";
    let _ = connection.call_method(Some(SERVICE), PATH, Some(registry), "Register", &("tacito", nothing));
    let portal = Proxy::new(connection, SERVICE, PATH, SHORTCUTS)?;
    let created = request(connection, |token| {
        let options: Options<'_> = HashMap::from([
            ("handle_token", Value::from(token)),
            ("session_handle_token", Value::from(token)),
        ]);
        portal.call("CreateSession", &(options,))
    })?;
    let session = created.and_then(|results| results.get("session_handle")?.downcast_ref::<String>().ok());
    let Some(session) = session else { return Ok(false) };
    let session = ObjectPath::try_from(session)?;
    let presses = portal.receive_signal("Activated")?;
    let bound = request(connection, |token| {
        let description: Options<'_> = HashMap::from([
            ("description", Value::from(phrase!("Open the notes").text)),
            ("preferred_trigger", Value::from("CTRL+ALT+n")),
        ]);
        let options: Options<'_> = HashMap::from([("handle_token", Value::from(token))]);
        portal.call("BindShortcuts", &(&session, vec![(NOTES, description)], "", options))
    })?;
    if bound.is_none() {
        return Ok(false);
    }
    let engine = engine.clone();
    std::thread::spawn(move || {
        for _press in presses {
            let _ = engine.send(Message::NotesShortcut);
        }
    });
    Ok(true)
}

#[cfg(test)]
mod tests {
    use super::local_path;

    #[test]
    fn the_address_of_a_file_becomes_a_path() {
        assert_eq!(local_path("file:///home/sam/Im%C3%A1genes/a%20b.png"), "/home/sam/Imágenes/a b.png");
        assert_eq!(local_path("file:///tmp/100%"), "/tmp/100%");
    }
}
