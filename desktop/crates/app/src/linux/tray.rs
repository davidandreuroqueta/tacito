use super::portal;
use crate::icon;
use ksni::blocking::{Handle, TrayMethods};
use ksni::menu::{CheckmarkItem, StandardItem, SubMenu};
use ksni::{MenuItem, OfflineReason, ToolTip};
use std::env;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::mpsc::Sender;
use std::sync::{Arc, Mutex, PoisonError};
use tacito_core::{log, phrase};
use tacito_engine::{Entry, MenuAction, Message, Reach, Tray};
use zbus::blocking::Connection;

const SIDES: [usize; 2] = [22, 44];
const DARK_PANELS: [&str; 4] = ["gnome", "unity", "cinnamon", "pantheon"];

struct Item {
    tray: Tray,
    light: bool,
    shown: Arc<AtomicBool>,
    engine: Sender<Message>,
}

pub struct TrayIcon {
    handle: Mutex<Option<Handle<Item>>>,
    shown: Arc<AtomicBool>,
    light: bool,
    engine: Sender<Message>,
}

impl Item {
    fn choose(&self, action: &MenuAction) {
        let _ = self.engine.send(Message::Menu(action.clone()));
    }
}

fn item(entry: &Entry) -> MenuItem<Item> {
    match entry {
        Entry::Separator => MenuItem::Separator,
        Entry::Info(label) => {
            StandardItem { label: escaped(label), enabled: false, ..StandardItem::default() }.into()
        }
        Entry::Action { label, action, enabled, checked: None } => {
            let action = action.clone();
            StandardItem {
                label: escaped(label),
                enabled: *enabled,
                activate: Box::new(move |item: &mut Item| item.choose(&action)),
                ..StandardItem::default()
            }
            .into()
        }
        Entry::Action { label, action, enabled, checked: Some(checked) } => {
            let action = action.clone();
            CheckmarkItem {
                label: escaped(label),
                enabled: *enabled,
                checked: *checked,
                activate: Box::new(move |item: &mut Item| item.choose(&action)),
                ..CheckmarkItem::default()
            }
            .into()
        }
        Entry::Submenu { label, entries } => SubMenu {
            label: escaped(label),
            submenu: entries.iter().map(item).collect(),
            ..SubMenu::default()
        }
        .into(),
    }
}

fn escaped(label: &str) -> String {
    label.replace('_', "__")
}

impl ksni::Tray for Item {
    const MENU_ON_ACTIVATE: bool = true;

    fn id(&self) -> String {
        "tacito".into()
    }

    fn title(&self) -> String {
        "Tácito".into()
    }

    fn x_ayatana_label(&self) -> String {
        self.tray.text.clone()
    }

    fn tool_tip(&self) -> ToolTip {
        ToolTip { title: "Tácito".into(), description: self.tray.text.clone(), ..ToolTip::default() }
    }

    fn icon_pixmap(&self) -> Vec<ksni::Icon> {
        let pixmaps = SIDES.map(|side| {
            let picture = icon::paint(self.tray.icon, side, self.light);
            let data =
                picture.pixels.into_iter().flat_map(|[red, green, blue, alpha]| [alpha, red, green, blue]);
            let side = i32::try_from(picture.side).unwrap_or_default();
            ksni::Icon { width: side, height: side, data: data.collect() }
        });
        pixmaps.into()
    }

    fn menu(&self) -> Vec<MenuItem<Self>> {
        self.tray.entries.iter().map(item).collect()
    }

    fn watcher_online(&self) {
        self.shown.store(true, Ordering::Release);
    }

    fn watcher_offline(&self, _reason: OfflineReason) -> bool {
        self.shown.store(false, Ordering::Release);
        true
    }
}

fn has_dark_panel(connection: &Connection) -> bool {
    let desktop = env::var("XDG_CURRENT_DESKTOP").unwrap_or_default().to_lowercase();
    DARK_PANELS.iter().any(|name| desktop.contains(name)) || portal::prefers_dark(connection).unwrap_or(true)
}

impl TrayIcon {
    pub fn new(connection: Option<&Connection>, engine: &Sender<Message>) -> TrayIcon {
        TrayIcon {
            handle: Mutex::new(None),
            shown: Arc::new(AtomicBool::new(false)),
            light: connection.is_none_or(has_dark_panel),
            engine: engine.clone(),
        }
    }

    pub fn show(&self, tray: &Tray) {
        let mut handle = self.handle.lock().unwrap_or_else(PoisonError::into_inner);
        if let Some(handle) = handle.as_ref() {
            handle.update(|item| item.tray.clone_from(tray));
            return;
        }
        self.shown.store(true, Ordering::Release);
        let item = Item {
            tray: tray.clone(),
            light: self.light,
            shown: Arc::clone(&self.shown),
            engine: self.engine.clone(),
        };
        match item.assume_sni_available(true).spawn() {
            Ok(started) => *handle = Some(started),
            Err(error) => {
                self.shown.store(false, Ordering::Release);
                log!("tray: {error}");
            }
        }
    }

    pub fn reach(&self) -> Reach {
        if self.shown.load(Ordering::Acquire) {
            return Reach::Works;
        }
        Reach::Missing(phrase!(
            "This desktop shows no tray icons. On GNOME, install the AppIndicator extension; until then, open Tácito from the applications menu"
        ))
    }
}

#[cfg(test)]
mod tests {
    use super::{Item, item};
    use ksni::{MenuItem, Tray as _};
    use std::sync::Arc;
    use std::sync::mpsc;
    use tacito_engine::{Entry, Icon, MenuAction, Message, Tray};

    fn action(label: &str, checked: Option<bool>) -> Entry {
        Entry::Action { label: label.into(), action: MenuAction::Pause, enabled: true, checked }
    }

    #[test]
    fn the_menu_keeps_the_order_and_sends_the_action() {
        let (engine, heard) = mpsc::channel();
        let entries = vec![
            Entry::Info("Waiting for meetings".into()),
            Entry::Separator,
            Entry::Submenu { label: "Recent".into(), entries: vec![action("a_b", Some(true))] },
            action("Pause", None),
        ];
        let tray = Tray { icon: Icon::Idle, text: "1:02".into(), entries };
        let mut shown = Item { tray, light: true, shown: Arc::default(), engine };
        let menu = shown.menu();
        assert!(matches!(&menu[0], MenuItem::Standard(line) if !line.enabled));
        assert!(matches!(menu[1], MenuItem::Separator));
        let MenuItem::SubMenu(recent) = &menu[2] else { unreachable!() };
        assert!(
            matches!(&recent.submenu[0], MenuItem::Checkmark(line) if line.checked && line.label == "a__b")
        );
        let MenuItem::Standard(pause) = &menu[3] else { unreachable!() };
        (pause.activate)(&mut shown);
        assert!(matches!(heard.try_recv(), Ok(Message::Menu(MenuAction::Pause))));
        assert_eq!(shown.x_ayatana_label(), "1:02");
        assert!(matches!(item(&Entry::Separator), MenuItem::Separator));
    }

    #[test]
    fn the_icon_is_sent_in_network_order() {
        let (engine, _heard) = mpsc::channel();
        let tray = Tray { icon: Icon::Recording, text: String::new(), entries: Vec::new() };
        let shown = Item { tray, light: true, shown: Arc::default(), engine };
        let icons = shown.icon_pixmap();
        assert_eq!((icons[0].width, icons[1].height), (22, 44));
        let middle = (22 * 11 + 11) * 4;
        assert_eq!(icons[0].data[middle..middle + 4], [0xFF, 0xFF, 0x3B, 0x30]);
    }
}
