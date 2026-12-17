use crate::linux::graph::OWN_PREFIX;
use crate::tracks::{Side, Track};
use crate::{Clip, Levels};
use pipewire::core::CoreRc;
use pipewire::properties::PropertiesBox;
use pipewire::spa::param::ParamType;
use pipewire::spa::param::audio::{AudioFormat, AudioInfoRaw};
use pipewire::spa::pod::serialize::PodSerializer;
use pipewire::spa::pod::{Object, Pod, Value};
use pipewire::spa::utils::{Direction, SpaTypes};
use pipewire::stream::{Stream, StreamFlags, StreamListener, StreamRc};
use rustix::time::{ClockId, clock_gettime};
use std::cell::RefCell;
use std::io::Cursor;
use std::rc::Rc;
use std::sync::Arc;
use tacito_core::wav::SAMPLE_RATE;

const LATENCY: &str = "4096/48000";
const SAMPLE_BYTES: usize = size_of::<f32>();

pub type Attempt<T> = Result<T, pipewire::Error>;

pub struct Capturing {
    stream: StreamRc,
    _listener: StreamListener<Reader>,
}

pub struct Playing {
    _stream: StreamRc,
    _listener: StreamListener<Writer>,
}

struct Reader {
    track: Rc<RefCell<Track>>,
    levels: Arc<Levels>,
    samples: Vec<f32>,
    channels: usize,
}

struct Writer {
    clip: Clip,
    position: usize,
    ended: Box<dyn Fn()>,
}

pub enum Origin {
    Microphone(Option<String>),
    Wired,
    WholeSystem,
}

pub fn seconds_now() -> f64 {
    let now = clock_gettime(ClockId::Monotonic);
    now.tv_sec as f64 + now.tv_nsec as f64 / 1e9
}

fn properties(name: &str, category: &str, extra: &[(&str, &str)]) -> PropertiesBox {
    let common = [
        ("media.type", "Audio"),
        ("media.category", category),
        ("media.name", "Tácito"),
        ("application.name", "Tácito"),
        ("node.name", name),
        ("node.latency", LATENCY),
    ];
    common.into_iter().chain(extra.iter().copied()).collect()
}

fn format(channels: usize) -> Vec<u8> {
    let mut info = AudioInfoRaw::new();
    info.set_format(AudioFormat::F32LE);
    info.set_rate(SAMPLE_RATE);
    info.set_channels(channels as u32);
    let mut positions = [0; pipewire::spa::sys::SPA_AUDIO_MAX_CHANNELS as usize];
    if channels == 2 {
        positions[0] = pipewire::spa::sys::SPA_AUDIO_CHANNEL_FL;
        positions[1] = pipewire::spa::sys::SPA_AUDIO_CHANNEL_FR;
    } else {
        positions[0] = pipewire::spa::sys::SPA_AUDIO_CHANNEL_MONO;
    }
    info.set_position(positions);
    let object = Object {
        type_: SpaTypes::ObjectParamFormat.as_raw(),
        id: ParamType::EnumFormat.as_raw(),
        properties: info.into(),
    };
    let cursor = Cursor::new(Vec::new());
    PodSerializer::serialize(cursor, &Value::Object(object))
        .map(|(cursor, _)| cursor.into_inner())
        .unwrap_or_default()
}

fn connect(stream: &Stream, direction: Direction, channels: usize) -> Attempt<()> {
    let bytes = format(channels);
    let mut parameters: Vec<&Pod> = Pod::from_bytes(&bytes).into_iter().collect();
    stream.connect(direction, None, StreamFlags::AUTOCONNECT | StreamFlags::MAP_BUFFERS, &mut parameters)
}

impl Capturing {
    pub fn open(
        core: &CoreRc,
        origin: &Origin,
        track: &Rc<RefCell<Track>>,
        levels: &Arc<Levels>,
    ) -> Attempt<Capturing> {
        let side = track.borrow().side;
        let channels = if side == Side::Me { 1 } else { 2 };
        let extra: &[(&str, &str)] = match origin {
            Origin::Microphone(Some(serial)) => &[("target.object", serial)],
            Origin::Microphone(None) => &[],
            Origin::Wired => &[("node.autoconnect", "false")],
            Origin::WholeSystem => &[("stream.capture.sink", "true")],
        };
        let name = format!("{OWN_PREFIX}{}", side.name());
        let stream = StreamRc::new(core.clone(), &name, properties(&name, "Capture", extra))?;
        let reader =
            Reader { track: Rc::clone(track), levels: Arc::clone(levels), samples: Vec::new(), channels };
        let listener = stream
            .add_local_listener_with_user_data(reader)
            .process(|stream, reader| reader.read(stream))
            .register()?;
        connect(&stream, Direction::Input, channels)?;
        Ok(Capturing { stream, _listener: listener })
    }

    pub fn node(&self) -> u32 {
        self.stream.node_id()
    }
}

impl Reader {
    fn read(&mut self, stream: &Stream) {
        let cycle = stream.time().map_or(0, |time| time.now());
        let now = if cycle > 0 { cycle as f64 / 1e9 } else { seconds_now() };
        while let Some(mut buffer) = stream.dequeue_buffer() {
            let Some(data) = buffer.datas_mut().first_mut() else { continue };
            let (offset, size) = (data.chunk().offset() as usize, data.chunk().size() as usize);
            let Some(bytes) = data.data().and_then(|bytes| bytes.get(offset..offset + size)) else {
                continue;
            };
            self.samples.clear();
            self.samples
                .extend(bytes.as_chunks::<SAMPLE_BYTES>().0.iter().map(|sample| f32::from_le_bytes(*sample)));
            if !self.samples.is_empty() {
                self.track.borrow_mut().receive(&self.samples, self.channels, now, &self.levels);
            }
        }
    }
}

impl Playing {
    pub fn open(core: &CoreRc, clip: Clip, ended: Box<dyn Fn()>) -> Attempt<Playing> {
        let name = format!("{OWN_PREFIX}clip");
        let stream = StreamRc::new(core.clone(), &name, properties(&name, "Playback", &[]))?;
        let listener = stream
            .add_local_listener_with_user_data(Writer { clip, position: 0, ended })
            .process(|stream, writer| writer.write(stream))
            .register()?;
        connect(&stream, Direction::Output, 1)?;
        Ok(Playing { _stream: stream, _listener: listener })
    }
}

impl Writer {
    fn write(&mut self, stream: &Stream) {
        let Some(mut buffer) = stream.dequeue_buffer() else { return };
        let requested = usize::try_from(buffer.requested()).unwrap_or(0);
        let Some(data) = buffer.datas_mut().first_mut() else { return };
        let Some(bytes) = data.data() else { return };
        let room = bytes.len() / SAMPLE_BYTES;
        let count = if requested == 0 { room } else { requested.min(room) };
        let mut samples = vec![0.0; count];
        let copied = self.clip.fill(self.position, &mut samples);
        for (output, sample) in bytes.as_chunks_mut::<SAMPLE_BYTES>().0.iter_mut().zip(&samples) {
            *output = sample.to_le_bytes();
        }
        let chunk = data.chunk_mut();
        *chunk.offset_mut() = 0;
        *chunk.stride_mut() = SAMPLE_BYTES as i32;
        *chunk.size_mut() = (count * SAMPLE_BYTES) as u32;
        if copied == 0 {
            (self.ended)();
        }
        self.position += copied;
    }
}
