use super::x11::{self, Display};
use crate::filming::Area;
use crate::region::{PINK, between, borders, chosen, failed, picture};
use std::path::Path;
use tacito_core::l10n::Phrase;
use tacito_core::phrase;
use x11rb::CURRENT_TIME;
use x11rb::connection::Connection as _;
use x11rb::errors::ReplyOrIdError;
use x11rb::protocol::Event;
use x11rb::protocol::xproto::{
    ConfigureWindowAux, ConnectionExt as _, CreateWindowAux, EventMask, GrabMode, GrabStatus, Window,
    WindowClass,
};
use x11rb::wrapper::ConnectionExt as _;

const CROSSHAIR: u16 = 34;
const LEFT_BUTTON: u8 = 1;
const ESCAPE: u32 = 0xFF1B;

struct Frame {
    sides: [Window; 4],
}

pub fn capture(home: &Path) -> Result<Vec<u8>, Phrase> {
    let display = Display::open().ok_or_else(|| phrase!("The graphical session does not answer"))?;
    let area = select(&display).map_err(|error| failed(error.to_string()))?;
    let area = area.ok_or_else(|| Phrase::verbatim(""))?;
    picture(home, &x11::grab(area))
}

fn select(display: &Display) -> Result<Option<Area>, ReplyOrIdError> {
    let connection = &display.connection;
    let font = connection.generate_id()?;
    connection.open_font(font, b"cursor")?;
    let cursor = connection.generate_id()?;
    connection.create_glyph_cursor(
        cursor,
        font,
        font,
        CROSSHAIR,
        CROSSHAIR + 1,
        0,
        0,
        0,
        u16::MAX,
        u16::MAX,
        u16::MAX,
    )?;
    let mask = EventMask::BUTTON_PRESS | EventMask::BUTTON_RELEASE | EventMask::POINTER_MOTION;
    let (mode, root) = (GrabMode::ASYNC, display.root);
    let pointer =
        connection.grab_pointer(false, root, mask, mode, mode, x11rb::NONE, cursor, CURRENT_TIME)?.reply()?;
    if pointer.status != GrabStatus::SUCCESS {
        return Ok(None);
    }
    connection.grab_keyboard(false, root, CURRENT_TIME, mode, mode)?.reply()?;
    let frame = Frame::new(display)?;
    let chosen = drag(display, &frame);
    frame.remove(display)?;
    connection.ungrab_pointer(CURRENT_TIME)?;
    connection.ungrab_keyboard(CURRENT_TIME)?;
    connection.sync()?;
    chosen
}

fn drag(display: &Display, frame: &Frame) -> Result<Option<Area>, ReplyOrIdError> {
    let mut start = None;
    loop {
        match display.connection.wait_for_event()? {
            Event::ButtonPress(press) if press.detail == LEFT_BUTTON => {
                start = Some((press.root_x.into(), press.root_y.into()));
            }
            Event::ButtonPress(_) => return Ok(None),
            Event::MotionNotify(motion) => {
                if let Some(start) = start {
                    frame.place(display, between(start, (motion.root_x.into(), motion.root_y.into())))?;
                }
            }
            Event::ButtonRelease(release) => {
                let end = (release.root_x.into(), release.root_y.into());
                return Ok(start.and_then(|start| chosen(between(start, end))));
            }
            Event::KeyPress(press) => {
                let symbols = display.connection.get_keyboard_mapping(press.detail, 1)?.reply()?.keysyms;
                if symbols.contains(&ESCAPE) {
                    return Ok(None);
                }
            }
            _ => {}
        }
    }
}

impl Frame {
    fn new(display: &Display) -> Result<Frame, ReplyOrIdError> {
        let mut sides = [0; 4];
        for side in &mut sides {
            *side = display.connection.generate_id()?;
            let look = CreateWindowAux::new().override_redirect(1).background_pixel(PINK);
            let class = WindowClass::INPUT_OUTPUT;
            display.connection.create_window(0, *side, display.root, -10, -10, 1, 1, 0, class, 0, &look)?;
            display.connection.map_window(*side)?;
        }
        display.connection.flush()?;
        Ok(Frame { sides })
    }

    fn place(&self, display: &Display, area: Area) -> Result<(), ReplyOrIdError> {
        for (side, border) in self.sides.iter().zip(borders(area)) {
            let place = ConfigureWindowAux::new().x(border.x).y(border.y);
            let place = place.width(border.width).height(border.height);
            display.connection.configure_window(*side, &place)?;
        }
        display.connection.flush()?;
        Ok(())
    }

    fn remove(&self, display: &Display) -> Result<(), ReplyOrIdError> {
        for side in self.sides {
            display.connection.destroy_window(side)?;
        }
        Ok(())
    }
}
