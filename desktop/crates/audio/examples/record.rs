use std::path::PathBuf;
use std::time::Duration;
use std::{env, thread};
use tacito_audio::{CaptureRequest, Sound};
use tacito_core::config::MeetingApp;

fn main() {
    let mut arguments = env::args().skip(1);
    let folder = PathBuf::from(arguments.next().unwrap_or_else(|| ".".into()));
    let seconds = arguments.next().and_then(|text| text.parse().ok()).unwrap_or(5);
    let app = arguments.next().map(|program| MeetingApp {
        name: program.clone(),
        bundles: vec![program],
        browser: false,
    });
    let sound = Sound::open(|notice| println!("{notice:?}"));
    thread::sleep(Duration::from_secs(1));
    let request = CaptureRequest {
        me: folder.join("me.wav"),
        others: folder.join("others.wav"),
        app,
        use_meeting_microphone: true,
    };
    println!("{:?}", sound.start(request));
    for _ in 0..seconds {
        thread::sleep(Duration::from_secs(1));
        println!("{:?}", sound.levels());
    }
    println!("{:?}", sound.stop());
}
