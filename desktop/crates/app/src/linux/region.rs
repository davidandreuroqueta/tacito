use super::x11::{self, Display};
use crate::filming::Area;
use std::path::Path;
use std::process::{Command, Stdio};
use tacito_core::l10n::Phrase;
use tacito_core::phrase;
use tacito_core::platform::find_program;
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
const PINK: u32 = 0x00FF_2D55;
const THICKNESS: u32 = 2;
const SMALLEST: u32 = 4;

struct Frame {
    sides: [Window; 4],
}

pub fn capture(home: &Path) -> Result<Vec<u8>, Phrase> {
    let failed = |reason: String| phrase!("The desktop could not take the screenshot: %@", reason);
    let program = find_program("ffmpeg", home)
        .ok_or_else(|| phrase!("ffmpeg is missing: install it to record the screen"))?;
    let display = Display::open().ok_or_else(|| phrase!("The graphical session does not answer"))?;
    let area = select(&display).map_err(|error| failed(error.to_string()))?;
    let area = area.ok_or_else(|| Phrase::verbatim(""))?;
    let mut command = Command::new(program);
    command.args(["-hide_banner", "-loglevel", "error", "-draw_mouse", "0"]).args(x11::grab(area));
    command.args(["-frames:v", "1", "-c:v", "png", "-f", "image2pipe", "-"]).stdin(Stdio::null());
    let output = command.output().map_err(|error| failed(error.to_string()))?;
    if output.stdout.is_empty() {
        return Err(failed(String::from_utf8_lossy(&output.stderr).trim().to_owned()));
    }
    Ok(output.stdout)
}

pub fn between(start: (i16, i16), end: (i16, i16)) -> Area {
    Area {
        x: start.0.min(end.0).into(),
        y: start.1.min(end.1).into(),
        width: start.0.abs_diff(end.0).into(),
        height: start.1.abs_diff(end.1).into(),
    }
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
                start = Some((press.root_x, press.root_y));
            }
            Event::ButtonPress(_) => return Ok(None),
            Event::MotionNotify(motion) => {
                if let Some(start) = start {
                    frame.place(display, between(start, (motion.root_x, motion.root_y)))?;
                }
            }
            Event::ButtonRelease(release) => {
                let area = start.map(|start| between(start, (release.root_x, release.root_y)));
                return Ok(area.filter(|area| area.width >= SMALLEST && area.height >= SMALLEST));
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
        let border = THICKNESS as i32;
        let (right, bottom) = (area.x + area.width as i32, area.y + area.height as i32);
        let across = area.width + 2 * THICKNESS;
        let places = [
            (area.x - border, area.y - border, across, THICKNESS),
            (area.x - border, bottom, across, THICKNESS),
            (area.x - border, area.y, THICKNESS, area.height.max(1)),
            (right, area.y, THICKNESS, area.height.max(1)),
        ];
        for (side, (x, y, width, height)) in self.sides.iter().zip(places) {
            let place = ConfigureWindowAux::new().x(x).y(y).width(width).height(height);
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

#[cfg(test)]
mod tests {
    use super::between;
    use crate::filming::Area;

    #[test]
    fn a_region_can_be_dragged_in_any_direction() {
        let area = Area { x: 10, y: 20, width: 30, height: 5 };
        assert_eq!(between((10, 20), (40, 25)), area);
        assert_eq!(between((40, 25), (10, 20)), area);
    }
}
