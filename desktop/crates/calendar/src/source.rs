use crate::caldav;
use crate::occurrences::events;
use chrono::{DateTime, Local};
use serde::{Deserialize, Serialize};
use std::fs;
use std::sync::LazyLock;
use std::time::Duration;
use tacito_core::events::Event;
use tacito_core::l10n::Phrase;
use tacito_core::phrase;
use ureq::Agent;

const TIMEOUT: Duration = Duration::from_secs(20);
const LARGEST_REPLY: u64 = 20 * 1024 * 1024;
const USER_AGENT: &str = "Tacito";
const DOWNLOAD: &str = "GET";

static AGENT: LazyLock<Agent> = LazyLock::new(|| {
    Agent::config_builder()
        .timeout_global(Some(TIMEOUT))
        .user_agent(USER_AGENT)
        .allow_non_standard_methods(true)
        .tls_config(ureq::tls::TlsConfig::builder().provider(ureq::tls::TlsProvider::NativeTls).build())
        .build()
        .into()
});

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Kind {
    Link,
    Account,
    File,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct Source {
    pub id: String,
    pub name: String,
    pub kind: Kind,
    #[serde(default)]
    pub user: String,
    #[serde(default)]
    pub address: String,
}

#[derive(Clone, Default)]
pub struct Credentials {
    pub user: String,
    pub password: String,
}

#[derive(Clone, Debug)]
pub struct Window {
    pub since: DateTime<Local>,
    pub until: DateTime<Local>,
}

pub struct Request<'a> {
    pub method: &'a str,
    pub address: &'a str,
    pub credentials: Option<&'a Credentials>,
    pub headers: &'a [(&'a str, &'a str)],
    pub body: String,
}

pub struct Reply {
    pub status: u16,
    pub location: Option<String>,
    pub text: String,
}

pub fn load(source: &Source, secret: &str, window: &Window) -> Result<Vec<Event>, Phrase> {
    let text = match source.kind {
        Kind::File => fs::read_to_string(&source.address)
            .map_err(|error| phrase!("I cannot read %@: %@", &source.address, error.to_string()))?,
        Kind::Link => {
            let address = secret.trim();
            let address = address
                .get(..9)
                .filter(|scheme| scheme.eq_ignore_ascii_case("webcal://"))
                .map_or_else(|| address.to_owned(), |_| format!("https://{}", &address[9..]));
            let request = Request {
                method: DOWNLOAD,
                address: &address,
                credentials: None,
                headers: &[],
                body: String::new(),
            };
            accepted(send(request)?)?
        }
        Kind::Account => {
            let credentials = Credentials { user: source.user.clone(), password: secret.to_owned() };
            caldav::fetch(&source.address, &credentials, window)?
        }
    };
    if !text.contains("BEGIN:VCALENDAR") && source.kind != Kind::Account {
        return Err(phrase!("That address does not return a calendar"));
    }
    Ok(events(&text, &source.name, &source.user, window))
}

pub fn accepted(reply: Reply) -> Result<String, Phrase> {
    match reply.status {
        200..300 => Ok(reply.text),
        401 | 403 => Err(phrase!("The calendar rejects the user or the password")),
        status => Err(phrase!("The calendar answers with the error %@", status.to_string())),
    }
}

pub fn send(request: Request) -> Result<Reply, Phrase> {
    if !is_safe(request.address) {
        return Err(phrase!("The address of a calendar must start with https://"));
    }
    let mut builder = ureq::http::Request::builder().method(request.method).uri(request.address);
    for (name, value) in request.headers {
        builder = builder.header(*name, *value);
    }
    if let Some(Credentials { user, password }) = request.credentials {
        builder = builder.header("Authorization", basic(user, password));
    }
    let unreachable = |error: ureq::Error| phrase!("I cannot reach the calendar: %@", error.to_string());
    let built = builder.body(request.body).map_err(|_| phrase!("That address is not valid"))?;
    let mut options = AGENT.configure_request(built).http_status_as_error(false);
    if request.method != DOWNLOAD {
        options = options.max_redirects(0);
    }
    let mut response = AGENT.run(options.build()).map_err(unreachable)?;
    let status = response.status().as_u16();
    let location =
        response.headers().get("location").and_then(|value| value.to_str().ok()).map(str::to_owned);
    let text = response.body_mut().with_config().limit(LARGEST_REPLY).lossy_utf8(true).read_to_string();
    Ok(Reply { status, location, text: text.map_err(unreachable)? })
}

fn basic(user: &str, password: &str) -> String {
    use base64::Engine;
    let joined = format!("{user}:{password}");
    format!("Basic {}", base64::engine::general_purpose::STANDARD.encode(joined))
}

fn is_safe(address: &str) -> bool {
    let address = address.to_lowercase();
    address.starts_with("https://") || address.starts_with("http://127.0.0.1:")
}
