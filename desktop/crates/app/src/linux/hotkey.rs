use super::x11::Display;
use std::sync::mpsc::Sender;
use tacito_core::{log, phrase};
use tacito_engine::{Message, Reach};
use x11rb::connection::Connection as _;
use x11rb::errors::ReplyError;
use x11rb::protocol::Event;
use x11rb::protocol::xproto::{ConnectionExt as _, GrabMode, Keycode, ModMask};

const LOWER_N: u32 = 0x6E;

pub fn watch(engine: &Sender<Message>, found: impl Fn(Reach)) {
    let Some(display) = Display::open() else {
        found(Reach::Missing(phrase!("The graphical session does not answer")));
        return;
    };
    match grab(&display) {
        Ok(()) => found(Reach::Works),
        Err(error) => {
            log!("shortcut: {error}");
            found(Reach::Missing(phrase!("Another program uses %@", super::SHORTCUT_LABEL)));
            return;
        }
    }
    while let Ok(event) = display.connection.wait_for_event() {
        match event {
            Event::KeyPress(_) => {
                let _ = engine.send(Message::NotesShortcut);
            }
            Event::MappingNotify(_) => {
                let _ = display.connection.ungrab_key(0_u8, display.root, ModMask::ANY);
                let _ = grab(&display);
            }
            _ => {}
        }
    }
}

fn grab(display: &Display) -> Result<(), ReplyError> {
    let Some(code) = key_code(display)? else { return Ok(()) };
    let chosen = ModMask::CONTROL | ModMask::M1;
    for locks in [ModMask::default(), ModMask::LOCK, ModMask::M2, ModMask::LOCK | ModMask::M2] {
        let grabbed = display.connection.grab_key(
            false,
            display.root,
            chosen | locks,
            code,
            GrabMode::ASYNC,
            GrabMode::ASYNC,
        )?;
        grabbed.check()?;
    }
    Ok(())
}

fn key_code(display: &Display) -> Result<Option<Keycode>, ReplyError> {
    let setup = display.connection.setup();
    let (first, last) = (setup.min_keycode, setup.max_keycode);
    let mapping = display.connection.get_keyboard_mapping(first, last - first + 1)?.reply()?;
    let width = usize::from(mapping.keysyms_per_keycode).max(1);
    let position = mapping.keysyms.chunks(width).position(|symbols| symbols.first() == Some(&LOWER_N));
    Ok(position.and_then(|position| u8::try_from(position).ok()).map(|position| first + position))
}
