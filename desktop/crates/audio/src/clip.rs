use std::path::Path;
use std::process::{Command, Stdio};
use std::time::Duration;
use tacito_core::l10n::Phrase;
use tacito_core::phrase;
use tacito_core::process::without_console;
use tacito_core::wav::SAMPLE_RATE;

const LONGEST: Duration = Duration::from_secs(120);

#[derive(Clone, Debug, Default, PartialEq)]
pub struct Clip {
    pub samples: Vec<f32>,
}

pub fn read_clip(program: &Path, file: &Path, start: f64, end: f64) -> Result<Clip, Phrase> {
    let length = (end - start).clamp(0.1, LONGEST.as_secs_f64());
    let mut command = Command::new(program);
    command.args(["-nostdin", "-v", "error", "-ss", &format!("{:.3}", start.max(0.0)), "-i"]).arg(file);
    command.args(["-t", &format!("{length:.3}"), "-vn", "-ac", "1", "-ar", &SAMPLE_RATE.to_string()]);
    command.args(["-f", "f32le", "-"]).stdin(Stdio::null());
    without_console(&mut command);
    let failed = |reason: String| phrase!("I cannot play the audio: %@", reason);
    let output = command.output().map_err(|error| failed(error.to_string()))?;
    if output.stdout.is_empty() {
        return Err(failed(String::from_utf8_lossy(&output.stderr).trim().to_owned()));
    }
    let samples = output.stdout.as_chunks::<4>().0.iter().map(|bytes| f32::from_le_bytes(*bytes)).collect();
    Ok(Clip { samples })
}

impl Clip {
    pub fn fill(&self, position: usize, output: &mut [f32]) -> usize {
        let rest = self.samples.get(position..).unwrap_or_default();
        let count = rest.len().min(output.len());
        output[..count].copy_from_slice(&rest[..count]);
        output[count..].fill(0.0);
        count
    }
}

#[cfg(test)]
mod tests {
    use super::{Clip, read_clip};
    use std::path::Path;

    #[test]
    fn the_end_of_a_clip_is_silence() {
        let clip = Clip { samples: vec![0.1, 0.2, 0.3] };
        let mut output = [9.0; 2];
        assert_eq!((clip.fill(0, &mut output), output), (2, [0.1, 0.2]));
        assert_eq!((clip.fill(2, &mut output), output), (1, [0.3, 0.0]));
        assert_eq!((clip.fill(9, &mut output), output), (0, [0.0, 0.0]));
    }

    #[test]
    fn a_missing_player_is_explained() {
        let failure = read_clip(Path::new("/nowhere/ffmpeg"), Path::new("x.wav"), 0.0, 1.0).unwrap_err();
        assert!(failure.english.starts_with("I cannot play the audio: "));
    }
}
