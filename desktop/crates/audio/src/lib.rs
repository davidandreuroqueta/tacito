mod clip;
#[cfg(target_os = "linux")]
mod linux;
mod tracks;
#[cfg(windows)]
mod windows;

#[cfg(target_os = "linux")]
pub use linux::Sound;
#[cfg(windows)]
pub use windows::Sound;

pub use clip::{Clip, read_clip};
pub use tracks::Levels;

use std::collections::BTreeMap;
use std::path::PathBuf;
use tacito_core::config::MeetingApp;
use tacito_core::l10n::Phrase;

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct MicrophoneUser {
    pub programs: Vec<String>,
    pub process: Option<u32>,
}

#[derive(Clone, Debug, PartialEq)]
pub enum Notice {
    MicrophoneUsers(Vec<MicrophoneUser>),
    Incident(Phrase),
    ClipEnded,
    Unavailable(Phrase),
    Available,
}

#[derive(Clone, Debug)]
pub struct CaptureRequest {
    pub me: PathBuf,
    pub others: PathBuf,
    pub app: Option<MeetingApp>,
    pub use_meeting_microphone: bool,
}

#[derive(Clone, Debug, Default, PartialEq)]
pub struct Captured {
    pub seconds: Vec<f64>,
    pub microphones: Vec<String>,
    pub sources: Vec<String>,
    pub inserted_silence: BTreeMap<String, f64>,
}
