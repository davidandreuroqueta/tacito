use crate::{CaptureRequest, Captured};
use std::fmt::Display;
use std::io;
use std::sync::atomic::{AtomicU32, Ordering};
use tacito_core::l10n::Phrase;
use tacito_core::phrase;
use tacito_core::wav::WavTrack;

#[derive(Debug, Default)]
pub struct Levels {
    me: AtomicU32,
    others: AtomicU32,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Side {
    Me,
    Others,
}

impl Side {
    pub fn name(self) -> &'static str {
        match self {
            Side::Me => "me",
            Side::Others => "others",
        }
    }
}

impl Levels {
    pub fn read(&self) -> (f32, f32) {
        let value = |level: &AtomicU32| f32::from_bits(level.load(Ordering::Relaxed));
        (value(&self.me), value(&self.others))
    }

    pub fn store(&self, side: Side, peak: f32) {
        let level = match side {
            Side::Me => &self.me,
            Side::Others => &self.others,
        };
        level.store(peak.to_bits(), Ordering::Relaxed);
    }
}

pub struct Track {
    pub side: Side,
    wav: WavTrack,
    mixed: Vec<f32>,
    pub last_block: f64,
    pub history: Vec<String>,
    failure: Option<String>,
}

impl Track {
    pub fn create(side: Side, request: &CaptureRequest, origin: f64) -> io::Result<Track> {
        let path = match side {
            Side::Me => &request.me,
            Side::Others => &request.others,
        };
        let wav = WavTrack::create(path, origin)?;
        Ok(Track { side, wav, mixed: Vec::new(), last_block: origin, history: Vec::new(), failure: None })
    }

    pub fn receive(&mut self, interleaved: &[f32], channels: usize, now: f64, levels: &Levels) {
        self.last_block = now;
        mix(interleaved, channels, &mut self.mixed);
        let at = now - self.mixed.len() as f64 / f64::from(tacito_core::wav::SAMPLE_RATE);
        if let Err(error) = self.wav.receive(&self.mixed, at) {
            self.failure.get_or_insert_with(|| error.to_string());
        }
        levels.store(self.side, self.wav.peak);
    }

    pub fn take_failure(&mut self) -> Option<Phrase> {
        let failure = self.failure.take()?;
        Some(phrase!("%@.wav: could not write (%@)", self.side.name(), failure))
    }

    pub fn comes_from(&mut self, source: &str) -> bool {
        let new = self.history.last().is_none_or(|last| last != source);
        if new {
            self.history.push(source.to_owned());
        }
        new
    }

    pub fn finish(self, end: f64, captured: &mut Captured) -> Result<(), impl Display> {
        let silence = self.wav.inserted_silence;
        captured.inserted_silence.insert(self.side.name().to_owned(), silence);
        match self.side {
            Side::Me => captured.microphones = self.history,
            Side::Others => captured.sources = self.history,
        }
        self.wav.finish(end).map(|seconds| captured.seconds.push(seconds))
    }
}

fn mix(interleaved: &[f32], channels: usize, mixed: &mut Vec<f32>) {
    mixed.clear();
    let channels = channels.max(1);
    let share = 1.0 / channels as f32;
    mixed.extend(interleaved.chunks_exact(channels).map(|frame| frame.iter().sum::<f32>() * share));
}

#[cfg(test)]
mod tests {
    use super::{Levels, Side, Track, mix};
    use crate::{CaptureRequest, Captured};

    #[test]
    fn channels_are_averaged() {
        let mut mixed = vec![9.0];
        mix(&[0.5, 0.1, -0.2, 0.2, 1.0], 2, &mut mixed);
        assert_eq!(mixed, [0.3, 0.0]);
        mix(&[0.5, 0.1], 1, &mut mixed);
        assert_eq!(mixed, [0.5, 0.1]);
    }

    #[test]
    fn a_track_remembers_where_its_audio_came_from() {
        let folder = tempfile::tempdir().unwrap();
        let request = CaptureRequest {
            me: folder.path().join("me.wav"),
            others: folder.path().join("others.wav"),
            app: None,
            use_meeting_microphone: true,
        };
        let levels = Levels::default();
        let mut track = Track::create(Side::Me, &request, 0.0).unwrap();
        assert!(track.comes_from("Headset") && !track.comes_from("Headset") && track.comes_from("Built-in"));
        track.receive(&[0.5; 9600], 2, 0.1, &levels);
        assert_eq!(levels.read(), (0.5, 0.0));
        assert!(track.take_failure().is_none());
        let mut captured = Captured::default();
        assert!(track.finish(1.0, &mut captured).is_ok());
        assert_eq!(captured.seconds, [1.0]);
        assert_eq!(captured.microphones, ["Headset", "Built-in"]);
        assert_eq!(captured.inserted_silence["me"], 0.0);
        assert!(
            Track::create(Side::Others, &CaptureRequest { others: "/nowhere/x".into(), ..request }, 0.0)
                .is_err()
        );
    }
}
