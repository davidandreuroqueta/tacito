use crate::linux::session::{Happening, Happenings};
use crate::linux::streams::Playing;
use crate::{Clip, Notice};
use pipewire::core::CoreRc;
use std::rc::Rc;

#[derive(Default)]
pub struct Player {
    current: Option<Playing>,
}

impl Player {
    pub fn play(&mut self, core: Option<&CoreRc>, clip: Clip, happenings: &Happenings) -> Option<Notice> {
        self.current = None;
        let later = Rc::clone(happenings);
        let ended = Box::new(move || later.borrow_mut().push_back(Happening::ClipEnded));
        self.current = core.and_then(|core| Playing::open(core, clip, ended).ok());
        self.current.is_none().then_some(Notice::ClipEnded)
    }

    pub fn stop(&mut self) -> bool {
        self.current.take().is_some()
    }
}
