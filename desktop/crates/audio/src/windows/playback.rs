use super::streams::format;
use crate::Clip;
use std::sync::mpsc::{self, RecvTimeoutError, Sender};
use std::thread;
use std::time::Duration;
use tacito_core::log;
use wasapi::{AudioClient, AudioRenderClient, DeviceEnumerator, Direction, StreamMode, WasapiError};

const FILL_EVERY: Duration = Duration::from_millis(50);
const BUFFER_HNS: i64 = 2_000_000;

pub struct Playing {
    _stopping: Sender<()>,
}

struct Writer {
    client: AudioClient,
    render: AudioRenderClient,
    clip: Clip,
    position: usize,
}

impl Playing {
    pub fn open(clip: Clip, ended: impl FnOnce() + Send + 'static) -> Playing {
        let (stopping, stopped) = mpsc::channel::<()>();
        let body = move || {
            let started = wasapi::initialize_mta().ok().map_err(WasapiError::from);
            let played = started.and_then(|()| Writer::open(clip)).and_then(|mut writer| {
                while writer.fill()? {
                    if stopped.recv_timeout(FILL_EVERY) != Err(RecvTimeoutError::Timeout) {
                        break;
                    }
                }
                writer.client.stop_stream()
            });
            if let Err(error) = played {
                log!("sound: the clip does not play: {error}");
            }
            ended();
        };
        if let Err(error) = thread::Builder::new().name("clip".into()).spawn(body) {
            log!("sound: the clip does not play: {error}");
        }
        Playing { _stopping: stopping }
    }
}

impl Writer {
    fn open(clip: Clip) -> Result<Writer, WasapiError> {
        let device = DeviceEnumerator::new()?.get_default_device(Direction::Render)?;
        let mut client = device.get_iaudioclient()?;
        let mode = StreamMode::PollingShared { autoconvert: true, buffer_duration_hns: BUFFER_HNS };
        client.initialize_client(&format(1), Direction::Render, mode, None)?;
        let render = client.get_audiorenderclient()?;
        let mut writer = Writer { client, render, clip, position: 0 };
        writer.fill()?;
        writer.client.start_stream()?;
        Ok(writer)
    }

    fn fill(&mut self) -> Result<bool, WasapiError> {
        if self.position >= self.clip.samples.len() {
            return Ok(self.client.get_current_padding()? > 0);
        }
        let room = self.client.get_available_space_in_frames()? as usize;
        let mut samples = vec![0.0; room.min(self.clip.samples.len() - self.position)];
        self.position += self.clip.fill(self.position, &mut samples);
        let bytes: Vec<u8> = samples.iter().flat_map(|sample| sample.to_le_bytes()).collect();
        self.render.write_to_device(&bytes, None)?;
        Ok(true)
    }
}
