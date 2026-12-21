use chrono::{Local, TimeDelta};
use std::io::{BufRead, BufReader, Read, Write};
use std::net::TcpListener;
use std::thread::{self, JoinHandle};
use tacito_calendar::{Collection, Credentials, Kind, Source, Window, discover, load};

struct Exchange {
    expected: &'static str,
    status: u16,
    location: Option<String>,
    body: String,
}

fn reply(expected: &'static str, status: u16, body: impl Into<String>) -> Exchange {
    Exchange { expected, status, location: None, body: body.into() }
}

fn moved(expected: &'static str, status: u16, location: &str) -> Exchange {
    Exchange { location: Some(location.into()), ..reply(expected, status, "Moved") }
}

fn server(exchanges: Vec<Exchange>) -> (String, JoinHandle<Vec<String>>) {
    let listener = TcpListener::bind("127.0.0.1:0").unwrap();
    let address = format!("http://{}", listener.local_addr().unwrap());
    let handle = thread::spawn(move || {
        exchanges
            .into_iter()
            .map(|exchange| {
                let (mut stream, _) = listener.accept().unwrap();
                let mut reader = BufReader::new(stream.try_clone().unwrap());
                let mut head = String::new();
                while !head.ends_with("\r\n\r\n") {
                    assert_ne!(reader.read_line(&mut head).unwrap(), 0);
                }
                let length = head.lines().find_map(|line| {
                    let (name, value) = line.split_once(':')?;
                    name.eq_ignore_ascii_case("content-length")
                        .then(|| value.trim().parse::<usize>().unwrap())
                });
                let mut body = vec![0; length.unwrap_or(0)];
                reader.read_exact(&mut body).unwrap();
                assert!(head.starts_with(exchange.expected), "{head}");
                let (status, text) = (exchange.status, exchange.body);
                let location =
                    exchange.location.map(|place| format!("Location: {place}\r\n")).unwrap_or_default();
                let head_out = format!(
                    "HTTP/1.1 {status} X\r\nConnection: close\r\n{location}Content-Length: {}\r\n\r\n",
                    text.len()
                );
                stream.write_all(head_out.as_bytes()).unwrap();
                stream.write_all(text.as_bytes()).unwrap();
                head + &String::from_utf8(body).unwrap()
            })
            .collect()
    });
    (address, handle)
}

fn window() -> Window {
    let now = Local::now();
    Window { since: now - TimeDelta::hours(1), until: now + TimeDelta::hours(2) }
}

fn soon() -> String {
    let start = (Local::now() + TimeDelta::minutes(5)).to_utc().format("%Y%m%dT%H%M%SZ");
    format!(
        "BEGIN:VCALENDAR\nBEGIN:VEVENT\nUID:1\nSUMMARY:Review\nDTSTART:{start}\nDURATION:PT30M\nEND:VEVENT\nEND:VCALENDAR\n"
    )
}

fn source(kind: Kind, address: &str) -> Source {
    Source { id: "1".into(), name: "Work".into(), kind, user: "bob".into(), address: address.into() }
}

fn account() -> Credentials {
    Credentials { user: "bob".into(), password: "invented".into() }
}

fn multistatus(content: &str) -> String {
    format!(
        r#"<d:multistatus xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav">{content}</d:multistatus>"#
    )
}

#[test]
fn a_private_link_is_downloaded() {
    let (address, server) = server(vec![reply("GET /private.ics", 200, soon())]);
    let found = load(&source(Kind::Link, ""), &format!("{address}/private.ics"), &window()).unwrap();
    assert_eq!(found[0].title, "Review");
    assert!(!server.join().unwrap()[0].to_lowercase().contains("authorization"));
}

#[test]
fn a_file_is_read_from_the_disk() {
    let folder = tempfile::tempdir().unwrap();
    let path = folder.path().join("work.ics");
    assert!(load(&source(Kind::File, path.to_str().unwrap()), "", &window()).is_err());
    std::fs::write(&path, soon()).unwrap();
    assert_eq!(load(&source(Kind::File, path.to_str().unwrap()), "", &window()).unwrap().len(), 1);
}

#[test]
fn problems_are_explained() {
    let error = |secret: &str| load(&source(Kind::Link, ""), secret, &window()).unwrap_err().english;
    assert_eq!(error("http://calendar.example/x.ics"), "The address of a calendar must start with https://");
    let (address, _server) =
        server(vec![reply("GET", 200, "<html>Sign in</html>"), reply("GET", 401, ""), reply("GET", 500, "")]);
    assert_eq!(error(&address), "That address does not return a calendar");
    assert_eq!(error(&address), "The calendar rejects the user or the password");
    assert_eq!(error(&address), "The calendar answers with the error 500");
    let closed = TcpListener::bind("127.0.0.1:0").unwrap().local_addr().unwrap();
    assert!(error(&format!("http://{closed}/x")).starts_with("I cannot reach the calendar"));
}

#[test]
fn the_calendars_of_an_account_are_found_and_read() {
    let calendars = multistatus(
        r#"<d:response><d:href>/home/</d:href><d:propstat><d:prop><d:resourcetype><d:collection/></d:resourcetype></d:prop></d:propstat></d:response>
<d:response><d:href>/home/work/</d:href><d:propstat><d:prop><d:displayname>Work</d:displayname><d:resourcetype><d:collection/><c:calendar/></d:resourcetype></d:prop></d:propstat></d:response>
<d:response><d:href>/home/errands/</d:href><d:propstat><d:prop><d:resourcetype><c:calendar/></d:resourcetype><c:supported-calendar-component-set><c:comp name="VTODO"/></c:supported-calendar-component-set></d:prop></d:propstat></d:response>"#,
    );
    let events = multistatus(&format!(
        "<d:response><d:propstat><d:prop><c:calendar-data>{}</c:calendar-data></d:prop></d:propstat></d:response>",
        soon()
    ));
    let principal = r#"<d:response><d:propstat><d:prop><d:current-user-principal><d:href>/me/</d:href></d:current-user-principal></d:prop></d:propstat></d:response>"#;
    let home = r#"<d:response><d:propstat><d:prop><c:calendar-home-set><d:href>/home/</d:href></c:calendar-home-set></d:prop></d:propstat></d:response>"#;
    let (address, server) = server(vec![
        reply("PROPFIND / ", 207, multistatus("")),
        reply("PROPFIND / ", 404, ""),
        moved("PROPFIND /.well-known/caldav", 301, "/dav"),
        moved("PROPFIND /dav ", 308, "/dav/"),
        reply("PROPFIND /dav/ ", 207, multistatus(principal)),
        reply("PROPFIND /me/", 207, multistatus(home)),
        reply("PROPFIND /home/", 207, calendars),
        reply("REPORT /home/work/", 207, events),
    ]);
    let found = discover(&format!("{address}/"), &account()).unwrap();
    assert_eq!(found, [Collection { name: "Work".into(), address: format!("{address}/home/work/") }]);
    let loaded = load(&source(Kind::Account, &found[0].address), "invented", &window()).unwrap();
    assert_eq!(loaded[0].title, "Review");
    let requests = server.join().unwrap();
    assert!(requests[7].contains("time-range"));
    assert!(
        requests
            .iter()
            .all(|request| request.to_lowercase().contains("authorization: basic ym9iomludmvudgvk"))
    );
}

#[test]
fn a_redirect_to_another_server_never_receives_the_password() {
    let elsewhere = TcpListener::bind("127.0.0.1:0").unwrap();
    elsewhere.set_nonblocking(true).unwrap();
    let away = format!("http://{}/dav/", elsewhere.local_addr().unwrap());
    let (address, server) = server(vec![
        moved("PROPFIND / ", 302, &away),
        moved("PROPFIND / ", 302, &away),
        moved("PROPFIND /.well-known/caldav", 302, &away),
    ]);
    let problem = discover(&format!("{address}/"), &account()).unwrap_err().english;
    assert_eq!(problem, "The calendar answers with the error 302");
    server.join().unwrap();
    assert!(elsewhere.accept().is_err());
}

#[test]
fn an_address_that_redirects_for_ever_is_given_up() {
    let (address, server) = server((0..6).map(|_| moved("REPORT /work/", 302, "/work/")).collect());
    let calendar = source(Kind::Account, &format!("{address}/work/"));
    let problem = load(&calendar, "invented", &window()).unwrap_err().english;
    assert_eq!(problem, "The calendar answers with the error 302");
    assert_eq!(server.join().unwrap().len(), 6);
}
