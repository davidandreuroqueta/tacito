use super::menu;
use super::shapes::{fill, instance, register};
use crate::icon;
use crate::order::Order;
use std::cell::RefCell;
use std::sync::mpsc::{self, Sender};
use std::sync::{Arc, Mutex, MutexGuard, PoisonError};
use std::thread;
use std::time::Duration;
use tacito_core::{log, phrase};
use tacito_engine::{Icon, Message, Reach, Tray};
use windows::Win32::Foundation::{ERROR_ALREADY_EXISTS, GetLastError, HWND, LPARAM, LRESULT, WPARAM};
use windows::Win32::System::Threading::CreateMutexW;
use windows::Win32::UI::Input::KeyboardAndMouse::{MOD_ALT, MOD_CONTROL, MOD_NOREPEAT, RegisterHotKey};
use windows::Win32::UI::Shell::{
    NIF_ICON, NIF_MESSAGE, NIF_SHOWTIP, NIF_TIP, NIM_ADD, NIM_DELETE, NIM_MODIFY, NIM_SETVERSION, NIN_SELECT,
    NOTIFYICON_VERSION_4, NOTIFYICONDATAW, Shell_NotifyIconW,
};
use windows::Win32::UI::WindowsAndMessaging::{
    ASFW_ANY, AllowSetForegroundWindow, CreateWindowExW, DefWindowProcW, DestroyIcon, DispatchMessageW,
    FindWindowW, GetMessageW, GetSystemMetrics, HICON, PostMessageW, RegisterWindowMessageW, SM_CXSMICON,
    WM_APP, WM_CONTEXTMENU, WM_ENDSESSION, WM_HOTKEY, WM_SETTINGCHANGE, WS_EX_TOOLWINDOW, WS_POPUP,
};
use windows::core::{PCWSTR, Result, w};
use windows_registry::CURRENT_USER;

const CLASS: PCWSTR = w!("io.github.davidandreuroqueta.Tacito");
const ONLY_ONE: PCWSTR = w!(r"Local\io.github.davidandreuroqueta.Tacito");
const THEME: &str = r"Software\Microsoft\Windows\CurrentVersion\Themes\Personalize";
const WM_TRAY: u32 = WM_APP + 1;
const WM_REFRESH: u32 = WM_APP + 2;
const WM_ORDER: u32 = WM_APP + 3;
const ICON_NUMBER: u32 = 1;
const SHORTCUT_NUMBER: i32 = 1;
const LETTER_N: u32 = 0x4E;
const NIN_KEYSELECT: u32 = NIN_SELECT | 1;
const ORDERS: [Order; 3] = [Order::Open, Order::Notes, Order::Quit];
const FIND_TRIES: u32 = 30;
const FIND_PAUSE: Duration = Duration::from_millis(100);
const START_LIMIT: Duration = Duration::from_secs(5);
const SESSION_END_LIMIT: Duration = Duration::from_secs(4);

struct State {
    tray: Option<Tray>,
    shown: Reach,
    shortcut: Reach,
}

type Board = Arc<Mutex<State>>;

pub struct Hub {
    window: Option<isize>,
    board: Board,
}

struct Post {
    window: HWND,
    board: Board,
    engine: Sender<Message>,
    taskbar_created: u32,
    added: bool,
    drawn: Option<(Icon, bool, HICON)>,
}

thread_local! {
    static POST: RefCell<Option<Post>> = const { RefCell::new(None) };
}

fn locked(board: &Board) -> MutexGuard<'_, State> {
    board.lock().unwrap_or_else(PoisonError::into_inner)
}

pub fn claim(order: Option<Order>) -> bool {
    let first = unsafe {
        let mutex = CreateMutexW(None, false, ONLY_ONE);
        mutex.is_ok() && GetLastError() != ERROR_ALREADY_EXISTS
    };
    if first {
        return true;
    }
    if let Some(index) = order.and_then(|order| ORDERS.iter().position(|known| *known == order)) {
        deliver(index);
    }
    false
}

fn deliver(index: usize) {
    for _ in 0..FIND_TRIES {
        if let Ok(window) = unsafe { FindWindowW(CLASS, None) } {
            unsafe {
                let _ = AllowSetForegroundWindow(ASFW_ANY);
                let _ = PostMessageW(Some(window), WM_ORDER, WPARAM(index), LPARAM(0));
            }
            return;
        }
        thread::sleep(FIND_PAUSE);
    }
}

impl Hub {
    pub fn idle() -> Hub {
        let missing = || Reach::Missing(phrase!("The notification area of Windows does not answer"));
        let state = State { tray: None, shown: missing(), shortcut: missing() };
        Hub { window: None, board: Arc::new(Mutex::new(state)) }
    }

    pub fn start(engine: &Sender<Message>) -> Hub {
        let mut hub = Hub::idle();
        let (board, engine) = (Arc::clone(&hub.board), engine.clone());
        let (ready, opened) = mpsc::channel();
        let body = move || match Post::open(board, engine) {
            Ok(post) => {
                let _ = ready.send(post.window.0 as isize);
                POST.with(|place| *place.borrow_mut() = Some(post));
                listen();
            }
            Err(error) => log!("tray: {error}"),
        };
        if let Err(error) = thread::Builder::new().name("desktop".into()).spawn(body) {
            log!("tray: {error}");
        }
        hub.window = opened.recv_timeout(START_LIMIT).ok();
        hub
    }

    pub fn show(&self, tray: &Tray) {
        locked(&self.board).tray = Some(tray.clone());
        if let Some(window) = self.window {
            let window = HWND(window as *mut _);
            let _ = unsafe { PostMessageW(Some(window), WM_REFRESH, WPARAM(0), LPARAM(0)) };
        }
    }

    pub fn tray(&self) -> Reach {
        locked(&self.board).shown.clone()
    }

    pub fn shortcut(&self) -> Reach {
        locked(&self.board).shortcut.clone()
    }
}

impl Drop for Hub {
    fn drop(&mut self) {
        if let Some(window) = self.window {
            let data = data(HWND(window as *mut _));
            let _ = unsafe { Shell_NotifyIconW(NIM_DELETE, &data) };
        }
    }
}

fn listen() {
    let mut message = Default::default();
    while unsafe { GetMessageW(&mut message, None, 0, 0) }.0 > 0 {
        unsafe { DispatchMessageW(&message) };
    }
}

fn data(window: HWND) -> NOTIFYICONDATAW {
    let size = u32::try_from(size_of::<NOTIFYICONDATAW>()).unwrap_or_default();
    NOTIFYICONDATAW { cbSize: size, hWnd: window, uID: ICON_NUMBER, ..NOTIFYICONDATAW::default() }
}

fn has_light_taskbar() -> bool {
    CURRENT_USER.open(THEME).and_then(|theme| theme.get_u32("SystemUsesLightTheme")).is_ok_and(|set| set == 1)
}

unsafe extern "system" fn procedure(window: HWND, message: u32, word: WPARAM, long: LPARAM) -> LRESULT {
    let entries = POST.with(|place| {
        let mut place = place.try_borrow_mut().ok()?;
        place.as_mut()?.receive(message, word, long)
    });
    if let Some(entries) = entries
        && let Some(action) = menu::choose(window, &entries)
    {
        POST.with(|place| {
            if let Ok(place) = place.try_borrow()
                && let Some(post) = place.as_ref()
            {
                let _ = post.engine.send(Message::Menu(action));
            }
        });
    }
    unsafe { DefWindowProcW(window, message, word, long) }
}

impl Post {
    fn open(board: Board, engine: Sender<Message>) -> Result<Post> {
        register(CLASS, procedure, Default::default(), Default::default())?;
        let window = unsafe {
            let (look, style) = (WS_EX_TOOLWINDOW, WS_POPUP);
            CreateWindowExW(
                look,
                CLASS,
                w!("Tácito"),
                style,
                0,
                0,
                0,
                0,
                None,
                None,
                Some(instance()?),
                None,
            )?
        };
        let taskbar_created = unsafe { RegisterWindowMessageW(w!("TaskbarCreated")) };
        let keys = MOD_CONTROL | MOD_ALT | MOD_NOREPEAT;
        let shortcut = match unsafe { RegisterHotKey(Some(window), SHORTCUT_NUMBER, keys, LETTER_N) } {
            Ok(()) => Reach::Works,
            Err(error) => {
                log!("shortcut: {error}");
                Reach::Missing(phrase!("Another program uses %@", super::SHORTCUT_LABEL))
            }
        };
        locked(&board).shortcut = shortcut;
        Ok(Post { window, board, engine, taskbar_created, added: false, drawn: None })
    }

    fn receive(&mut self, message: u32, word: WPARAM, long: LPARAM) -> Option<Vec<tacito_engine::Entry>> {
        match message {
            WM_TRAY if matches!(long.0 as u32 & 0xFFFF, NIN_SELECT | NIN_KEYSELECT | WM_CONTEXTMENU) => {
                return locked(&self.board).tray.as_ref().map(|tray| tray.entries.clone());
            }
            WM_REFRESH | WM_SETTINGCHANGE => self.draw(),
            WM_ORDER => {
                if let Some(order) = ORDERS.get(word.0) {
                    order.deliver(&self.engine);
                }
            }
            WM_HOTKEY => drop(self.engine.send(Message::NotesShortcut)),
            WM_ENDSESSION if word.0 != 0 => {
                let _ = self.engine.send(Message::Quit);
                thread::sleep(SESSION_END_LIMIT);
            }
            created if created == self.taskbar_created => {
                self.added = false;
                self.draw();
            }
            _ => {}
        }
        None
    }

    fn draw(&mut self) {
        let Some(tray) = locked(&self.board).tray.clone() else { return };
        let light = !has_light_taskbar();
        let mut data = data(self.window);
        data.uFlags = NIF_MESSAGE | NIF_TIP | NIF_SHOWTIP | NIF_ICON;
        data.uCallbackMessage = WM_TRAY;
        data.hIcon = self.icon(tray.icon, light);
        let text = if tray.text.is_empty() { "Tácito".into() } else { format!("Tácito · {}", tray.text) };
        fill(&mut data.szTip, &text);
        let what = if self.added { NIM_MODIFY } else { NIM_ADD };
        let mut shown = unsafe { Shell_NotifyIconW(what, &data) }.as_bool();
        if shown && !self.added {
            data.Anonymous.uVersion = NOTIFYICON_VERSION_4;
            shown = unsafe { Shell_NotifyIconW(NIM_SETVERSION, &data) }.as_bool();
        }
        self.added = shown;
        locked(&self.board).shown = if shown {
            Reach::Works
        } else {
            Reach::Missing(phrase!("The notification area of Windows does not answer"))
        };
    }

    fn icon(&mut self, icon: Icon, light: bool) -> HICON {
        if let Some((drawn, tone, handle)) = self.drawn
            && (drawn, tone) == (icon, light)
        {
            return handle;
        }
        let side = usize::try_from(unsafe { GetSystemMetrics(SM_CXSMICON) }).unwrap_or(16).max(16);
        let handle = menu::icon(&icon::paint(icon, side, light)).unwrap_or_default();
        if let Some((_, _, old)) = self.drawn.replace((icon, light, handle)) {
            let _ = unsafe { DestroyIcon(old) };
        }
        handle
    }
}

#[cfg(test)]
mod tests {
    use super::{Hub, data};
    use std::sync::mpsc;
    use std::time::Duration;
    use tacito_engine::{Icon, Message, Tray};
    use windows::Win32::Foundation::{HWND, LPARAM, WPARAM};
    use windows::Win32::UI::WindowsAndMessaging::PostMessageW;

    #[test]
    fn the_hidden_window_receives_the_orders() {
        let (engine, heard) = mpsc::channel();
        let hub = Hub::start(&engine);
        let window = HWND(hub.window.unwrap() as *mut _);
        assert_eq!(data(window).uID, super::ICON_NUMBER);
        hub.show(&Tray { icon: Icon::Idle, text: String::new(), entries: Vec::new() });
        unsafe { PostMessageW(Some(window), super::WM_ORDER, WPARAM(1), LPARAM(0)).unwrap() };
        let message = heard.recv_timeout(Duration::from_secs(5)).unwrap();
        assert!(matches!(message, Message::NotesShortcut));
    }
}
