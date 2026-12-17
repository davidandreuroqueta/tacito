use super::Links;
use std::collections::HashMap;
use tacito_core::l10n::Phrase;
use tacito_core::phrase;
use tacito_engine::Secrets;
use zbus::blocking::{Connection, Proxy};
use zbus::zvariant::{OwnedObjectPath, OwnedValue, Value};

const SERVICE: &str = "org.freedesktop.secrets";
const PATH: &str = "/org/freedesktop/secrets";
const COLLECTION: &str = "/org/freedesktop/secrets/aliases/default";
const NO_PROMPT: &str = "/";
const APP: &str = "tacito";

type Secret = (OwnedObjectPath, Vec<u8>, Vec<u8>, String);

pub struct Vault(Option<Connection>);

impl Vault {
    pub fn new(links: &Links) -> Vault {
        Vault(links.connection())
    }

    fn using<T>(&self, work: impl FnOnce(&Connection) -> zbus::Result<T>) -> Result<T, Phrase> {
        let connection = self.0.as_ref().ok_or_else(super::no_session_bus)?;
        work(connection).map_err(|error| {
            phrase!("The password store of the system does not answer: %@", error.to_string())
        })
    }
}

fn interface<'a>(connection: &Connection, path: &'a str, name: &'a str) -> zbus::Result<Proxy<'a>> {
    Proxy::new(connection, SERVICE, path, name)
}

fn attributes(account: &str) -> HashMap<&'static str, String> {
    HashMap::from([("service", APP.to_owned()), ("username", account.to_owned())])
}

fn confirm(connection: &Connection, prompt: &OwnedObjectPath) -> zbus::Result<bool> {
    if prompt.as_str() == NO_PROMPT {
        return Ok(true);
    }
    let prompt = interface(connection, prompt.as_str(), "org.freedesktop.Secret.Prompt")?;
    let mut completed = prompt.receive_signal("Completed")?;
    prompt.call_method("Prompt", &("",))?;
    let Some(answer) = completed.next() else { return Ok(false) };
    let (dismissed, _): (bool, OwnedValue) = answer.body().deserialize()?;
    Ok(!dismissed)
}

fn unlock(connection: &Connection, objects: &[OwnedObjectPath]) -> zbus::Result<bool> {
    let service = interface(connection, PATH, "org.freedesktop.Secret.Service")?;
    let (_, prompt): (Vec<OwnedObjectPath>, OwnedObjectPath) = service.call("Unlock", &(objects,))?;
    confirm(connection, &prompt)
}

fn find(connection: &Connection, account: &str) -> zbus::Result<Option<OwnedObjectPath>> {
    let service = interface(connection, PATH, "org.freedesktop.Secret.Service")?;
    let (open, locked): (Vec<OwnedObjectPath>, Vec<OwnedObjectPath>) =
        service.call("SearchItems", &(attributes(account),))?;
    if let Some(item) = open.into_iter().next() {
        return Ok(Some(item));
    }
    let Some(item) = locked.into_iter().next() else { return Ok(None) };
    Ok(unlock(connection, std::slice::from_ref(&item))?.then_some(item))
}

fn session(connection: &Connection) -> zbus::Result<OwnedObjectPath> {
    let service = interface(connection, PATH, "org.freedesktop.Secret.Service")?;
    let (_, session): (OwnedValue, OwnedObjectPath) =
        service.call("OpenSession", &("plain", Value::from("")))?;
    Ok(session)
}

fn read(connection: &Connection, account: &str) -> zbus::Result<Option<String>> {
    let Some(item) = find(connection, account)? else { return Ok(None) };
    let session = session(connection)?;
    let (secret,): (Secret,) = interface(connection, item.as_str(), "org.freedesktop.Secret.Item")?
        .call_method("GetSecret", &(session,))?
        .body()
        .deserialize()?;
    Ok(Some(String::from_utf8_lossy(&secret.2).into_owned()))
}

fn store(connection: &Connection, account: &str, secret: &str) -> zbus::Result<bool> {
    let collection = OwnedObjectPath::try_from(COLLECTION)?;
    if !unlock(connection, std::slice::from_ref(&collection))? {
        return Ok(false);
    }
    let label = format!("Tácito: {account}");
    let properties: HashMap<&str, Value<'_>> = HashMap::from([
        ("org.freedesktop.Secret.Item.Label", Value::from(label)),
        ("org.freedesktop.Secret.Item.Attributes", Value::from(attributes(account))),
    ]);
    let value = (session(connection)?, Vec::<u8>::new(), secret.as_bytes(), "text/plain");
    let (_, prompt): (OwnedObjectPath, OwnedObjectPath) =
        interface(connection, COLLECTION, "org.freedesktop.Secret.Collection")?
            .call("CreateItem", &(properties, value, true))?;
    confirm(connection, &prompt)
}

fn forget(connection: &Connection, account: &str) -> zbus::Result<bool> {
    let Some(item) = find(connection, account)? else { return Ok(true) };
    let prompt: OwnedObjectPath =
        interface(connection, item.as_str(), "org.freedesktop.Secret.Item")?.call("Delete", &())?;
    confirm(connection, &prompt)
}

impl Secrets for Vault {
    fn read(&self, account: &str) -> Result<Option<String>, Phrase> {
        self.using(|connection| read(connection, account))
    }

    fn write(&self, account: &str, secret: Option<&str>) -> Result<(), Phrase> {
        let done = self.using(|connection| match secret {
            Some(secret) => store(connection, account, secret),
            None => forget(connection, account),
        })?;
        if done { Ok(()) } else { Err(phrase!("The password store of the system stayed locked")) }
    }
}
