use super::devices::Endpoint;
use crate::Levels;
use crate::tracks::{Side, Track};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::mpsc::{self, RecvTimeoutError, Sender};
use std::sync::{Arc, Mutex, PoisonError};
use std::thread::{self, JoinHandle};
use std::time::Duration;
use tacito_core::log;
use tacito_core::wav::SAMPLE_RATE;
use wasapi::{
    AudioCaptureClient, AudioClient, DeviceEnumerator, Direction, SampleType, StreamMode, WasapiError,
    WaveFormat,
};
use windows::Win32::System::Performance::{QueryPerformanceCounter, QueryPerformanceFrequency};

const SAMPLE_BYTES: usize = size_of::<f32>();
const READ_EVERY: Duration = Duration::from_millis(100);
const OPEN_LIMIT: Duration = Duration::from_secs(5);
const BUFFER_HNS: i64 = 10_000_000;
const HNS_PER_SECOND: f64 = 1e7;

pub type Shared = Arc<Mutex<Track>>;

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Source {
    Endpoint(Endpoint),
    Process(u32),
}

pub struct Stream {
    pub source: Source,
    lost: Arc<AtomicBool>,
    stopping: Option<Sender<()>>,
    thread: Option<JoinHandle<()>>,
}

struct Reader {
    client: AudioClient,
    capture: AudioCaptureClient,
    bytes: Vec<u8>,
    samples: Vec<f32>,
    channels: usize,
}

pub fn seconds_now() -> f64 {
    let (mut count, mut frequency) = (0, 1);
    unsafe {
        let _ = QueryPerformanceCounter(&mut count);
        let _ = QueryPerformanceFrequency(&mut frequency);
    }
    count as f64 / frequency.max(1) as f64
}

pub fn format(channels: usize) -> WaveFormat {
    WaveFormat::new(32, 32, SampleType::Float, SAMPLE_RATE as usize, channels, None)
}

pub fn locked(track: &Shared) -> std::sync::MutexGuard<'_, Track> {
    track.lock().unwrap_or_else(PoisonError::into_inner)
}

impl Stream {
    pub fn open(source: Source, track: &Shared, levels: &Arc<Levels>) -> Result<Stream, String> {
        let (ready, opened) = mpsc::channel();
        let (stopping, stopped) = mpsc::channel::<()>();
        let lost = Arc::new(AtomicBool::new(false));
        let (wanted, track, levels, ended) =
            (source.clone(), Arc::clone(track), Arc::clone(levels), Arc::clone(&lost));
        let side = locked(&track).side;
        let body = move || {
            let started = wasapi::initialize_mta().ok().map_err(WasapiError::from);
            let reader = started.and_then(|()| Reader::open(&wanted, side));
            let mut reader = match reader {
                Ok(reader) => reader,
                Err(error) => return drop(ready.send(Err(error.to_string()))),
            };
            let _ = ready.send(Ok(()));
            while stopped.recv_timeout(READ_EVERY) == Err(RecvTimeoutError::Timeout) {
                if let Err(error) = reader.read(&track, &levels) {
                    log!("recording: the {} stream stopped: {error}", side.name());
                    ended.store(true, Ordering::Release);
                    return;
                }
            }
            let _ = reader.read(&track, &levels);
            let _ = reader.client.stop_stream();
        };
        let thread = thread::Builder::new().name(side.name().into()).spawn(body);
        let thread = thread.map_err(|error| error.to_string())?;
        opened.recv_timeout(OPEN_LIMIT).unwrap_or_else(|error| Err(error.to_string()))?;
        Ok(Stream { source, lost, stopping: Some(stopping), thread: Some(thread) })
    }

    pub fn is_lost(&self) -> bool {
        self.lost.load(Ordering::Acquire)
    }
}

impl Drop for Stream {
    fn drop(&mut self) {
        self.stopping = None;
        if let Some(thread) = self.thread.take() {
            let _ = thread.join();
        }
    }
}

impl Reader {
    fn open(source: &Source, side: Side) -> Result<Reader, WasapiError> {
        let channels = if side == Side::Me { 1 } else { 2 };
        let mut client = match source {
            Source::Endpoint(endpoint) => {
                DeviceEnumerator::new()?.get_device(&endpoint.id)?.get_iaudioclient()?
            }
            Source::Process(process) => AudioClient::new_application_loopback_client(*process, true)?,
        };
        let mode = StreamMode::PollingShared { autoconvert: true, buffer_duration_hns: BUFFER_HNS };
        client.initialize_client(&format(channels), Direction::Capture, mode, None)?;
        let capture = client.get_audiocaptureclient()?;
        client.start_stream()?;
        Ok(Reader { client, capture, bytes: Vec::new(), samples: Vec::new(), channels })
    }

    fn read(&mut self, track: &Shared, levels: &Levels) -> Result<(), WasapiError> {
        while let Some(frames) = self.capture.get_next_packet_size()?.filter(|frames| *frames > 0) {
            self.bytes.resize(frames as usize * self.channels * SAMPLE_BYTES, 0);
            let (read, packet) = self.capture.read_from_device(&mut self.bytes)?;
            let bytes = &self.bytes[..read as usize * self.channels * SAMPLE_BYTES];
            self.samples.clear();
            self.samples
                .extend(bytes.as_chunks::<SAMPLE_BYTES>().0.iter().map(|sample| f32::from_le_bytes(*sample)));
            let length = f64::from(read) / f64::from(SAMPLE_RATE);
            let timed = packet.timestamp > 0 && !packet.flags.timestamp_error;
            let end = if timed { packet.timestamp as f64 / HNS_PER_SECOND + length } else { seconds_now() };
            locked(track).receive(&self.samples, self.channels, end, levels);
        }
        Ok(())
    }
}
