use super::machine::program_of;
use crate::filming::{Area, View};
use std::env;
use tacito_core::config::MeetingApp;
use x11rb::connection::Connection as _;
use x11rb::errors::ReplyError;
use x11rb::protocol::randr::ConnectionExt as _;
use x11rb::protocol::xproto::{Atom, AtomEnum, ConnectionExt as _, Window};
use x11rb::rust_connection::RustConnection;

const LONGEST: u32 = 4096;

pub struct Display {
    pub connection: RustConnection,
    pub root: Window,
}

impl Display {
    pub fn open() -> Option<Display> {
        let (connection, screen) = x11rb::connect(None).ok()?;
        let root = connection.setup().roots.get(screen)?.root;
        Some(Display { connection, root })
    }

    fn atom(&self, name: &str) -> Result<Atom, ReplyError> {
        Ok(self.connection.intern_atom(false, name.as_bytes())?.reply()?.atom)
    }

    fn numbers(&self, window: Window, property: &str) -> Result<Vec<u32>, ReplyError> {
        let property = self.atom(property)?;
        let answer = self.connection.get_property(false, window, property, AtomEnum::ANY, 0, LONGEST)?;
        Ok(answer.reply()?.value32().map(Iterator::collect).unwrap_or_default())
    }

    fn text(&self, window: Window, property: Atom) -> Result<String, ReplyError> {
        let answer = self.connection.get_property(false, window, property, AtomEnum::ANY, 0, LONGEST)?;
        Ok(String::from_utf8_lossy(&answer.reply()?.value).into_owned())
    }

    fn windows(&self) -> Result<Vec<Window>, ReplyError> {
        self.numbers(self.root, "_NET_CLIENT_LIST")
    }

    fn title(&self, window: Window) -> Result<String, ReplyError> {
        let title = self.text(window, self.atom("_NET_WM_NAME")?)?;
        if title.is_empty() { self.text(window, AtomEnum::WM_NAME.into()) } else { Ok(title) }
    }

    fn belongs_to(&self, window: Window, app: &MeetingApp) -> bool {
        let process = self.numbers(window, "_NET_WM_PID").unwrap_or_default();
        let classes = self.text(window, AtomEnum::WM_CLASS.into()).unwrap_or_default();
        let names = process.first().map(|process| program_of(*process)).unwrap_or_default();
        names
            .iter()
            .map(String::as_str)
            .chain(classes.split('\0'))
            .any(|name| !name.is_empty() && app.runs_as(name))
    }

    fn area(&self, window: Window) -> Result<Area, ReplyError> {
        let shape = self.connection.get_geometry(window)?.reply()?;
        let place = self.connection.translate_coordinates(window, self.root, 0, 0)?.reply()?;
        Ok(Area {
            x: place.dst_x.into(),
            y: place.dst_y.into(),
            width: shape.width.into(),
            height: shape.height.into(),
        })
    }

    fn screens(&self) -> Result<Vec<Area>, ReplyError> {
        let mut monitors = self.connection.randr_get_monitors(self.root, true)?.reply()?.monitors;
        monitors.sort_by_key(|monitor| !monitor.primary);
        let areas: Vec<Area> = monitors
            .iter()
            .map(|monitor| Area {
                x: monitor.x.into(),
                y: monitor.y.into(),
                width: monitor.width.into(),
                height: monitor.height.into(),
            })
            .collect();
        if areas.is_empty() { Ok(vec![self.area(self.root)?]) } else { Ok(areas) }
    }
}

pub fn titles() -> Option<Vec<String>> {
    let display = Display::open()?;
    let windows = display.windows().ok()?;
    Some(windows.into_iter().filter_map(|window| display.title(window).ok()).collect())
}

pub fn view(app: Option<&MeetingApp>) -> Option<View> {
    let display = Display::open()?;
    let screens = display.screens().or_else(|_| display.area(display.root).map(|area| vec![area])).ok()?;
    let windows = app.map(|app| {
        let all = display.windows().unwrap_or_default();
        let own = all.into_iter().filter(|window| display.belongs_to(*window, app));
        own.filter_map(|window| display.area(window).ok())
            .filter(|area| area.width > 200 && area.height > 150)
            .collect()
    });
    Some(View { screens, windows: windows.unwrap_or_default(), input: grab })
}

pub fn grab(area: Area) -> Vec<String> {
    let display = env::var("DISPLAY").unwrap_or_else(|_| ":0".into());
    let size = format!("{}x{}", area.width, area.height);
    let place = format!("{display}+{},{}", area.x, area.y);
    ["-f", "x11grab", "-video_size", &size, "-i", &place].map(str::to_owned).into()
}
