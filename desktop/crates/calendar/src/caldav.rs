use crate::source::{Credentials, Reply, Request, Window, accepted, send};
use chrono::{DateTime, Local};
use roxmltree::{Document, Node};
use tacito_core::l10n::Phrase;
use tacito_core::phrase;

const CALDAV: &str = "urn:ietf:params:xml:ns:caldav";
const DAV: &str = "DAV:";
const XML: (&str, &str) = ("Content-Type", "application/xml; charset=utf-8");
const MOST_REDIRECTS: usize = 5;

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Collection {
    pub name: String,
    pub address: String,
}

struct Answer {
    address: String,
    text: String,
}

pub fn fetch(address: &str, credentials: &Credentials, window: &Window) -> Result<String, Phrase> {
    let (since, until) = (stamp(window.since), stamp(window.until));
    let body = format!(
        r#"<?xml version="1.0" encoding="utf-8"?><c:calendar-query xmlns:d="DAV:" xmlns:c="{CALDAV}"><d:prop><c:calendar-data/></d:prop><c:filter><c:comp-filter name="VCALENDAR"><c:comp-filter name="VEVENT"><c:time-range start="{since}" end="{until}"/></c:comp-filter></c:comp-filter></c:filter></c:calendar-query>"#
    );
    let answer = ask("REPORT", address, credentials, "1", &body)?;
    let document = parse(&answer.text)?;
    let data = document.descendants().filter(|node| node.has_tag_name((CALDAV, "calendar-data")));
    Ok(data.filter_map(|node| node.text()).collect::<Vec<_>>().join("\n"))
}

pub fn discover(address: &str, credentials: &Credentials) -> Result<Vec<Collection>, Phrase> {
    let here = collections(address, credentials);
    if let Ok(found) = &here
        && !found.is_empty()
    {
        return here;
    }
    let principal =
        linked(address, credentials, "<d:current-user-principal/>", (DAV, "current-user-principal"))
            .or_else(|error| {
                let well_known = absolute(address, "/.well-known/caldav");
                linked(
                    &well_known,
                    credentials,
                    "<d:current-user-principal/>",
                    (DAV, "current-user-principal"),
                )
                .map_err(|_| here.err().unwrap_or(error))
            })?;
    let home = linked(&principal, credentials, "<c:calendar-home-set/>", (CALDAV, "calendar-home-set"))?;
    let found = collections(&home, credentials)?;
    if found.is_empty() { Err(phrase!("That account has no calendars")) } else { Ok(found) }
}

fn stamp(moment: DateTime<Local>) -> String {
    moment.to_utc().format("%Y%m%dT%H%M%SZ").to_string()
}

fn ask(
    method: &str,
    address: &str,
    credentials: &Credentials,
    depth: &str,
    body: &str,
) -> Result<Answer, Phrase> {
    let headers = [XML, ("Depth", depth)];
    let mut address = address.to_owned();
    let mut redirects = 0;
    loop {
        let reply = send(Request {
            method,
            address: &address,
            credentials: Some(credentials),
            headers: &headers,
            body: body.to_owned(),
        })?;
        match moved(&address, &reply) {
            Some(next) if redirects < MOST_REDIRECTS => address = next,
            _ => return Ok(Answer { text: accepted(reply)?, address }),
        }
        redirects += 1;
    }
}

fn moved(address: &str, reply: &Reply) -> Option<String> {
    let location = reply.location.as_ref().filter(|_| matches!(reply.status, 301 | 302 | 307 | 308))?;
    let next = absolute(address, location);
    host_of(&next).eq_ignore_ascii_case(host_of(address)).then_some(next)
}

fn parse(text: &str) -> Result<Document<'_>, Phrase> {
    Document::parse(text).map_err(|_| phrase!("That address is not a calendar account"))
}

fn properties(wanted: &str) -> String {
    format!(
        r#"<?xml version="1.0" encoding="utf-8"?><d:propfind xmlns:d="DAV:" xmlns:c="{CALDAV}"><d:prop>{wanted}</d:prop></d:propfind>"#
    )
}

fn linked(
    address: &str,
    credentials: &Credentials,
    wanted: &str,
    tag: (&str, &str),
) -> Result<String, Phrase> {
    let answer = ask("PROPFIND", address, credentials, "0", &properties(wanted))?;
    let document = parse(&answer.text)?;
    let found = document
        .descendants()
        .find(|node| node.has_tag_name(tag))
        .and_then(|node| text_of(node, "href"))
        .ok_or_else(|| phrase!("That address is not a calendar account"))?;
    Ok(absolute(&answer.address, &found))
}

fn collections(address: &str, credentials: &Credentials) -> Result<Vec<Collection>, Phrase> {
    let wanted = "<d:displayname/><d:resourcetype/><c:supported-calendar-component-set/>";
    let answer = ask("PROPFIND", address, credentials, "1", &properties(wanted))?;
    let document = parse(&answer.text)?;
    let responses = document.descendants().filter(|node| node.has_tag_name((DAV, "response")));
    let found = responses.filter(|response| holds_events(*response)).filter_map(|response| {
        let link = text_of(response, "href")?;
        let last = link.trim_end_matches('/').rsplit('/').next().unwrap_or_default().to_owned();
        let name = text_of(response, "displayname").unwrap_or(last);
        Some(Collection { name, address: absolute(&answer.address, &link) })
    });
    Ok(found.collect())
}

fn holds_events(response: Node) -> bool {
    let is_calendar = response.descendants().any(|node| {
        node.has_tag_name((CALDAV, "calendar"))
            && node.parent().is_some_and(|parent| parent.has_tag_name((DAV, "resourcetype")))
    });
    let mut components = response.descendants().filter(|node| node.has_tag_name((CALDAV, "comp"))).peekable();
    let unstated = components.peek().is_none();
    is_calendar && (unstated || components.any(|node| node.attribute("name") == Some("VEVENT")))
}

fn text_of(node: Node, tag: &str) -> Option<String> {
    let found = node.descendants().find(|node| node.has_tag_name((DAV, tag)))?;
    found.text().map(|text| text.trim().to_owned()).filter(|text| !text.is_empty())
}

fn absolute(base: &str, link: &str) -> String {
    if link.contains("://") {
        return link.to_owned();
    }
    format!("{}/{}", host_of(base), link.trim_start_matches('/'))
}

fn host_of(address: &str) -> &str {
    let after_scheme = address.find("://").map_or(0, |position| position + 3);
    address[after_scheme..].find('/').map_or(address, |slash| &address[..after_scheme + slash])
}

#[cfg(test)]
mod tests {
    use super::absolute;

    #[test]
    fn relative_links_keep_the_host() {
        assert_eq!(absolute("https://a.example/dav/x", "/home/"), "https://a.example/home/");
        assert_eq!(absolute("https://a.example", "home"), "https://a.example/home");
        assert_eq!(absolute("https://a.example/x", "https://b.example/y"), "https://b.example/y");
    }
}
