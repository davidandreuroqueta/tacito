use crate::track::{Adjustment, Aligner};
use std::fs::File;
use std::io::{self, BufWriter, Seek, SeekFrom, Write};
use std::path::Path;

pub const SAMPLE_RATE: u32 = 48_000;
const HEADER_BYTES: u32 = 44;
const BYTES_PER_SAMPLE: u32 = 2;
const SAMPLES_BETWEEN_HEADERS: u64 = SAMPLE_RATE as u64 * 10;
const SILENCE: [u8; 4096] = [0; 4096];

pub struct WavTrack {
    file: BufWriter<File>,
    aligner: Aligner,
    samples: u64,
    header_at: u64,
    pub inserted_silence: f64,
    pub peak: f32,
}

impl WavTrack {
    pub fn create(path: &Path, origin: f64) -> io::Result<WavTrack> {
        let mut file = BufWriter::with_capacity(32 * 1024, File::create(path)?);
        file.write_all(&header(0))?;
        file.flush()?;
        let aligner = Aligner::new(origin, f64::from(SAMPLE_RATE));
        Ok(WavTrack { file, aligner, samples: 0, header_at: 0, inserted_silence: 0.0, peak: 0.0 })
    }

    pub fn receive(&mut self, block: &[f32], at: f64) -> io::Result<()> {
        let loudest = block.iter().fold(0.0_f32, |peak, sample| peak.max(sample.abs()));
        self.peak = loudest.max(self.peak * 0.9);
        let skipped = match self.aligner.adjustment(at) {
            Adjustment::None => 0,
            Adjustment::Silence(samples) => {
                self.write_silence(samples)?;
                self.inserted_silence += samples as f64 / f64::from(SAMPLE_RATE);
                0
            }
            Adjustment::Discard(samples) => usize::try_from(samples).unwrap_or(usize::MAX).min(block.len()),
        };
        let mut data = [0_u8; 2048];
        for chunk in block[skipped..].chunks(data.len() / 2) {
            for (bytes, sample) in data.as_chunks_mut::<2>().0.iter_mut().zip(chunk) {
                bytes.copy_from_slice(&((sample.clamp(-1.0, 1.0) * 32_767.0) as i16).to_le_bytes());
            }
            self.file.write_all(&data[..chunk.len() * 2])?;
        }
        self.advance((block.len() - skipped) as u64)
    }

    pub fn finish(mut self, end: f64) -> io::Result<f64> {
        self.write_silence(self.aligner.missing_until(end))?;
        self.write_header()?;
        self.file.get_ref().sync_data()?;
        Ok(self.aligner.seconds())
    }

    fn write_silence(&mut self, samples: u64) -> io::Result<()> {
        let mut left = samples * u64::from(BYTES_PER_SAMPLE);
        while left > 0 {
            let size = usize::try_from(left).unwrap_or(SILENCE.len()).min(SILENCE.len());
            self.file.write_all(&SILENCE[..size])?;
            left -= size as u64;
        }
        self.advance(samples)
    }

    fn advance(&mut self, samples: u64) -> io::Result<()> {
        self.samples += samples;
        self.aligner.record(samples);
        if self.samples - self.header_at >= SAMPLES_BETWEEN_HEADERS {
            self.write_header()?;
        }
        Ok(())
    }

    fn write_header(&mut self) -> io::Result<()> {
        self.header_at = self.samples;
        self.file.seek(SeekFrom::Start(0))?;
        self.file.write_all(&header(self.samples))?;
        self.file.seek(SeekFrom::End(0))?;
        Ok(())
    }
}

fn header(samples: u64) -> Vec<u8> {
    let most = u64::from(u32::MAX - HEADER_BYTES);
    let data =
        u32::try_from((samples * u64::from(BYTES_PER_SAMPLE)).min(most)).unwrap_or(u32::MAX - HEADER_BYTES);
    let mut bytes = Vec::with_capacity(HEADER_BYTES as usize);
    bytes.extend(b"RIFF");
    bytes.extend((data + HEADER_BYTES - 8).to_le_bytes());
    bytes.extend(b"WAVEfmt ");
    bytes.extend(16_u32.to_le_bytes());
    bytes.extend(1_u16.to_le_bytes());
    bytes.extend(1_u16.to_le_bytes());
    bytes.extend(SAMPLE_RATE.to_le_bytes());
    bytes.extend((SAMPLE_RATE * BYTES_PER_SAMPLE).to_le_bytes());
    bytes.extend(2_u16.to_le_bytes());
    bytes.extend(16_u16.to_le_bytes());
    bytes.extend(b"data");
    bytes.extend(data.to_le_bytes());
    bytes
}

#[cfg(test)]
mod tests {
    use super::{SAMPLE_RATE, WavTrack};
    use std::fs;

    fn field(bytes: &[u8], at: usize) -> u32 {
        u32::from_le_bytes(bytes[at..at + 4].try_into().unwrap())
    }

    #[test]
    fn a_track_is_a_mono_wav_as_long_as_the_recording() {
        let folder = tempfile::tempdir().unwrap();
        let path = folder.path().join("me.wav");
        let mut track = WavTrack::create(&path, 100.0).unwrap();
        let block = vec![0.5_f32; 4800];
        track.receive(&block, 100.0).unwrap();
        track.receive(&block, 101.0).unwrap();
        assert!((track.inserted_silence - 0.9).abs() < 1e-6);
        assert!((track.peak - 0.5).abs() < 1e-6);
        assert!((track.finish(102.0).unwrap() - 2.0).abs() < 1e-9);
        let bytes = fs::read(&path).unwrap();
        assert_eq!(&bytes[..4], b"RIFF");
        assert_eq!(field(&bytes, 24), SAMPLE_RATE);
        assert_eq!(field(&bytes, 40), 2 * 2 * SAMPLE_RATE);
        assert_eq!(bytes.len(), 44 + 4 * SAMPLE_RATE as usize);
        assert_eq!(i16::from_le_bytes([bytes[44], bytes[45]]), 16_383);
    }

    #[test]
    fn the_header_is_kept_up_to_date_while_recording() {
        let folder = tempfile::tempdir().unwrap();
        let path = folder.path().join("others.wav");
        let mut track = WavTrack::create(&path, 0.0).unwrap();
        let second = vec![2.0_f32; SAMPLE_RATE as usize];
        for index in 0..11 {
            track.receive(&second, f64::from(index)).unwrap();
        }
        let bytes = fs::read(&path).unwrap();
        assert_eq!(field(&bytes, 40), 10 * 2 * SAMPLE_RATE);
        track.receive(&second, 5.0).unwrap();
        assert!((track.finish(11.0).unwrap() - 11.0).abs() < 1e-9);
    }
}
