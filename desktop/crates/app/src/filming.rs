use crate::system::{self, Links};
use serde_json::Value;
use std::fs;
use std::io::{BufRead, BufReader, Read, Write};
use std::path::{Path, PathBuf};
use std::process::{Child, Command, Stdio};
use std::sync::mpsc::Sender;
use std::sync::{Arc, Mutex, PoisonError};
use std::thread::{self, JoinHandle};
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};
use tacito_audio::Notice;
use tacito_core::config::MeetingApp;
use tacito_core::l10n::Phrase;
use tacito_core::platform::{Folders, find_program};
use tacito_core::process::without_console;
use tacito_core::{files, log, meta, phrase};
use tacito_engine::{Message, Screen};

const FRAMES_PER_SECOND: u32 = 5;
const LARGEST_SIDE: u32 = 1920;
const START_LIMIT: Duration = Duration::from_secs(6);
const STOP_LIMIT: Duration = Duration::from_secs(8);
const ENCODERS: [(&str, &[&str]); 4] = [
    ("libx264", &["-preset", "veryfast", "-tune", "zerolatency"]),
    ("libopenh264", &[]),
    ("h264_mf", &[]),
    ("mpeg4", &[]),
];

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Area {
    pub x: i32,
    pub y: i32,
    pub width: u32,
    pub height: u32,
}

impl Area {
    fn shared_with(self, other: Area) -> u64 {
        let side = |start: i32, length: u32, other_start: i32, other_length: u32| {
            let end =
                (i64::from(start) + i64::from(length)).min(i64::from(other_start) + i64::from(other_length));
            u64::try_from(end - i64::from(start.max(other_start))).unwrap_or(0)
        };
        side(self.x, self.width, other.x, other.width) * side(self.y, self.height, other.y, other.height)
    }

    fn surface(self) -> u64 {
        u64::from(self.width) * u64::from(self.height)
    }
}

pub struct View {
    pub screens: Vec<Area>,
    pub windows: Vec<Area>,
    pub input: fn(Area) -> Vec<String>,
}

pub fn choose(windows: &[Area], screens: &[Area]) -> Option<usize> {
    let Some(largest) = windows.iter().max_by_key(|window| window.surface()) else {
        return (!screens.is_empty()).then_some(0);
    };
    let best = screens.iter().enumerate().rev().max_by_key(|(_, screen)| screen.shared_with(*largest));
    best.map(|(index, _)| index)
}

pub fn size(area: Area) -> (u32, u32) {
    let largest = area.width.max(area.height).max(1);
    let scale = (f64::from(LARGEST_SIDE) / f64::from(largest)).min(1.0);
    let even = |side: u32| ((f64::from(side) * scale / 2.0).round() as u32 * 2).max(2);
    (even(area.width), even(area.height))
}

pub fn bitrate((width, height): (u32, u32)) -> u32 {
    let bits = u64::from(width) * u64::from(height) * u64::from(FRAMES_PER_SECOND) / 20;
    u32::try_from(bits.clamp(250_000, 900_000)).unwrap_or(900_000)
}

fn encoder(listed: &str) -> (&'static str, &'static [&'static str]) {
    let available = |name: &str| listed.lines().any(|line| line.split_whitespace().nth(1) == Some(name));
    ENCODERS.into_iter().find(|(name, _)| available(name)).unwrap_or(ENCODERS[3])
}

fn arguments(input: Vec<String>, area: Area, listed: &str, file: &Path) -> Vec<String> {
    let (width, height) = size(area);
    let (name, options) = encoder(listed);
    let rate = bitrate((width, height));
    let mut all: Vec<String> =
        ["-hide_banner", "-nostats", "-y", "-framerate", &FRAMES_PER_SECOND.to_string()]
            .map(str::to_owned)
            .into();
    all.extend(input);
    all.extend(
        ["-an", "-vf", &format!("scale={width}:{height}"), "-threads", "1", "-c:v", name].map(str::to_owned),
    );
    all.extend(options.iter().map(|option| (*option).to_owned()));
    all.extend(["-b:v", &rate.to_string(), "-maxrate", &(rate * 2).to_string()].map(str::to_owned));
    all.extend(["-bufsize", &(rate * 4).to_string(), "-pix_fmt", "yuv420p"].map(str::to_owned));
    all.extend(["-g", &(FRAMES_PER_SECOND * 10).to_string()].map(str::to_owned));
    all.extend(["-movflags", "+frag_keyframe+empty_moov+default_base_moof"].map(str::to_owned));
    all.extend(["-progress", "pipe:1", &file.display().to_string()].map(str::to_owned));
    all
}

#[derive(Default)]
struct Progress {
    frames: u64,
    problem: String,
    ended: bool,
}

struct Filming {
    process: Child,
    file: PathBuf,
    offset: f64,
    description: Phrase,
    progress: Arc<Mutex<Progress>>,
    readers: Vec<JoinHandle<()>>,
    stopping: Arc<Mutex<bool>>,
}

pub struct Camera {
    home: PathBuf,
    links: Links,
    engine: Sender<Message>,
    filming: Mutex<Option<Filming>>,
}

fn locked<T>(mutex: &Mutex<T>) -> std::sync::MutexGuard<'_, T> {
    mutex.lock().unwrap_or_else(PoisonError::into_inner)
}

fn since_epoch() -> f64 {
    SystemTime::now().duration_since(UNIX_EPOCH).map_or(0.0, |elapsed| elapsed.as_secs_f64())
}

impl Camera {
    pub fn new(links: Links, folders: &Folders, engine: &Sender<Message>) -> Camera {
        Camera { home: folders.home.clone(), links, engine: engine.clone(), filming: Mutex::new(None) }
    }

    fn film(&self, file: &Path, app: Option<&MeetingApp>) -> Result<Filming, Phrase> {
        let started = since_epoch();
        let program = find_program("ffmpeg", &self.home)
            .ok_or_else(|| phrase!("ffmpeg is missing: install it to record the screen"))?;
        let view = self.links.view(app)?;
        let index = choose(&view.windows, &view.screens).ok_or_else(|| phrase!("there are no screens"))?;
        let screen = view.screens[index];
        let listed = encoders(&program);
        let mut command = Command::new(&program);
        command.args(arguments((view.input)(screen), screen, &listed, file));
        command.stdin(Stdio::piped()).stdout(Stdio::piped()).stderr(Stdio::piped());
        without_console(&mut command);
        let mut process =
            command.spawn().map_err(|error| phrase!("ffmpeg does not start: %@", error.to_string()))?;
        let progress = Arc::new(Mutex::new(Progress::default()));
        let stopping = Arc::new(Mutex::new(false));
        let readers = self.follow(&mut process, &progress, &stopping);
        let (width, height) = size(screen);
        let seen = match (app, view.windows.is_empty()) {
            (Some(app), false) => Phrase::verbatim(&app.name),
            _ => phrase!("no meeting window"),
        };
        let description = phrase!(
            "screen %lld of %lld (%@) · %lld×%lld · %@ %lld fps",
            index as i64 + 1,
            view.screens.len() as i64,
            &seen,
            i64::from(width),
            i64::from(height),
            encoder(&listed).0,
            i64::from(FRAMES_PER_SECOND)
        );
        let mut filming = Filming {
            process,
            file: file.to_path_buf(),
            offset: 0.0,
            description,
            progress,
            readers,
            stopping,
        };
        filming.await_first_frame()?;
        filming.offset = (since_epoch() - started - 1.0 / f64::from(FRAMES_PER_SECOND)).max(0.0);
        Ok(filming)
    }

    fn follow(
        &self,
        process: &mut Child,
        progress: &Arc<Mutex<Progress>>,
        stopping: &Arc<Mutex<bool>>,
    ) -> Vec<JoinHandle<()>> {
        let mut readers = Vec::new();
        if let Some(errors) = process.stderr.take() {
            let progress = Arc::clone(progress);
            readers.push(thread::spawn(move || {
                for line in BufReader::new(errors).lines().map_while(Result::ok) {
                    if !line.trim().is_empty() {
                        locked(&progress).problem = line.trim().to_owned();
                    }
                }
            }));
        }
        if let Some(output) = process.stdout.take() {
            let (progress, stopping, engine) =
                (Arc::clone(progress), Arc::clone(stopping), self.engine.clone());
            readers.push(thread::spawn(move || {
                count_frames(output, &progress);
                locked(&progress).ended = true;
                if !*locked(&stopping) && locked(&progress).frames > 0 {
                    let problem = locked(&progress).problem.clone();
                    let incident = phrase!("Screen recording was cut off: %@. The audio continues.", problem);
                    let _ = engine.send(Message::Sound(Notice::Incident(incident)));
                }
            }));
        }
        readers
    }
}

fn count_frames(output: impl Read, progress: &Mutex<Progress>) {
    for line in BufReader::new(output).lines().map_while(Result::ok) {
        if let Some(frames) = line.strip_prefix("frame=").and_then(|frames| frames.trim().parse().ok()) {
            locked(progress).frames = frames;
        }
    }
}

fn encoders(program: &Path) -> String {
    let mut command = Command::new(program);
    command.args(["-hide_banner", "-encoders"]).stdin(Stdio::null()).stderr(Stdio::null());
    without_console(&mut command);
    command.output().map(|output| String::from_utf8_lossy(&output.stdout).into_owned()).unwrap_or_default()
}

impl Filming {
    fn await_first_frame(&mut self) -> Result<(), Phrase> {
        let deadline = Instant::now() + START_LIMIT;
        while Instant::now() < deadline {
            let (frames, ended) = {
                let progress = locked(&self.progress);
                (progress.frames, progress.ended)
            };
            if frames > 0 {
                return Ok(());
            }
            if ended {
                break;
            }
            thread::sleep(Duration::from_millis(50));
        }
        self.finish();
        let _ = fs::remove_file(&self.file);
        let problem = locked(&self.progress).problem.clone();
        Err(Phrase::verbatim(if problem.is_empty() { "ffmpeg".to_owned() } else { problem }))
    }

    fn finish(&mut self) {
        *locked(&self.stopping) = true;
        if let Some(mut input) = self.process.stdin.take() {
            let _ = input.write_all(b"q");
        }
        let deadline = Instant::now() + STOP_LIMIT;
        while Instant::now() < deadline && matches!(self.process.try_wait(), Ok(None)) {
            thread::sleep(Duration::from_millis(20));
        }
        let _ = self.process.kill();
        let _ = self.process.wait();
        for reader in self.readers.drain(..) {
            let _ = reader.join();
        }
    }
}

impl Screen for Camera {
    fn start(&self, file: &Path, app: Option<&MeetingApp>) -> Result<(), Phrase> {
        if let Some(problem) = system::screen_problem() {
            return Err(problem);
        }
        let filming = self.film(file, app)?;
        log!("screen: recording {}", filming.description.english);
        *locked(&self.filming) = Some(filming);
        Ok(())
    }

    fn stop(&self) -> Option<Value> {
        let mut filming = locked(&self.filming).take()?;
        filming.finish();
        let frames = locked(&filming.progress).frames;
        let bytes = fs::metadata(&filming.file).map_or(0, |info| info.len());
        if frames == 0 || bytes == 0 {
            let _ = fs::remove_file(&filming.file);
            log!("screen: no frames; no video left");
            return None;
        }
        let megabytes = bytes / 1_048_576;
        let name = files::name_of(&filming.file);
        log!("screen: {frames} frames, {megabytes} MB → {name}");
        Some(meta::screen(&name, filming.offset, frames, &filming.description.text, megabytes))
    }
}

#[cfg(test)]
mod tests {
    use super::{Area, arguments, bitrate, choose, count_frames, encoder, size};
    use std::path::Path;
    use std::sync::Mutex;

    const LEFT: Area = Area { x: 0, y: 0, width: 1920, height: 1080 };
    const RIGHT: Area = Area { x: 1920, y: 0, width: 3840, height: 2160 };

    #[test]
    fn the_screen_with_most_of_the_meeting_window_is_recorded() {
        let window = Area { x: 1800, y: 100, width: 1200, height: 800 };
        let chat = Area { x: 10, y: 10, width: 300, height: 300 };
        assert_eq!(choose(&[chat, window], &[LEFT, RIGHT]), Some(1));
        assert_eq!(choose(&[chat], &[LEFT, RIGHT]), Some(0));
        assert_eq!(choose(&[], &[LEFT, RIGHT]), Some(0));
        assert_eq!(choose(&[], &[]), None);
    }

    #[test]
    fn a_large_screen_is_reduced_to_even_sides() {
        assert_eq!(size(LEFT), (1920, 1080));
        assert_eq!(size(RIGHT), (1920, 1080));
        assert_eq!(size(Area { x: 0, y: 0, width: 1367, height: 769 }), (1368, 770));
        assert_eq!(bitrate((1920, 1080)), 518_400);
        assert_eq!(bitrate((640, 360)), 250_000);
    }

    #[test]
    fn the_best_encoder_that_is_installed_is_used() {
        let listed = " V....D libopenh264          OpenH264\n V.S..D mpeg4   MPEG-4 part 2\n";
        assert_eq!(encoder(listed).0, "libopenh264");
        assert_eq!(encoder(&format!("{listed} V....D libx264 H.264")).0, "libx264");
        assert_eq!(encoder("").0, "mpeg4");
        let input = vec!["-f".to_owned(), "x11grab".to_owned()];
        let all = arguments(input, LEFT, listed, Path::new("screen.mp4")).join(" ");
        assert!(all.starts_with(
            "-hide_banner -nostats -y -framerate 5 -f x11grab -an -vf scale=1920:1080 -threads 1"
        ));
        assert!(all.contains("-c:v libopenh264 -b:v 518400") && all.ends_with("screen.mp4"));
    }

    #[test]
    fn the_frames_are_read_from_the_progress_of_ffmpeg() {
        let progress = Mutex::default();
        count_frames("frame=1\nfps=0.0\nprogress=continue\nframe=7\nprogress=end\n".as_bytes(), &progress);
        assert_eq!(progress.lock().unwrap().frames, 7);
    }
}
