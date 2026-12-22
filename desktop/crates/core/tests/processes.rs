#![cfg(unix)]

use std::fs;
use std::thread;
use std::time::{Duration, Instant};
use tacito_core::process::{Cancellation, Failure, Request, run};

fn shell(script: &str, limit: u64) -> Request {
    let mut request =
        Request::new("/bin/sh", &["-c".to_owned(), script.to_owned()], Duration::from_millis(limit));
    request.kill_grace = Duration::from_millis(300);
    request
}

#[test]
fn output_errors_and_code_are_collected() {
    let output = run(&shell("echo out; echo err >&2; exit 4", 5000), &Cancellation::default()).unwrap();
    assert_eq!((output.text.as_str(), output.errors.as_str(), output.code), ("out\n", "err", 4));
    let killed = run(&shell("kill -9 $$", 5000), &Cancellation::default()).unwrap();
    assert_eq!(killed.code, -9);
}

#[test]
fn input_and_environment_reach_the_process() {
    let mut request = shell("cat; printf %s \"$MARK\"", 5000);
    request.input = Some(b"typed ".to_vec());
    request.environment = vec![("MARK".into(), "here".into())];
    assert_eq!(run(&request, &Cancellation::default()).unwrap().text, "typed here");
}

#[test]
fn a_process_that_ignores_the_limit_is_killed() {
    let started = Instant::now();
    let failure = run(&shell("trap '' TERM; while :; do sleep 0.1; done", 200), &Cancellation::default());
    assert_eq!(failure, Err(Failure::TimedOut(Duration::from_millis(200))));
    assert!(started.elapsed() < Duration::from_secs(3));
}

#[test]
fn a_running_process_can_be_cancelled() {
    let cancellation = Cancellation::default();
    let from_outside = cancellation.clone();
    thread::spawn(move || {
        thread::sleep(Duration::from_millis(100));
        from_outside.cancel();
    });
    let started = Instant::now();
    assert_eq!(run(&shell("exec sleep 10", 20_000), &cancellation), Err(Failure::Cancelled));
    assert!(started.elapsed() < Duration::from_secs(5) && cancellation.is_cancelled());
    assert_eq!(run(&shell("exec sleep 10", 20_000), &cancellation), Err(Failure::Cancelled));
}

#[test]
fn one_cancellation_stops_every_process_that_shares_it() {
    let cancellation = Cancellation::default();
    let started = Instant::now();
    let running = [(); 2].map(|()| {
        let shared = cancellation.clone();
        thread::spawn(move || run(&shell("exec sleep 10", 20_000), &shared))
    });
    thread::sleep(Duration::from_millis(300));
    cancellation.cancel();
    for process in running {
        assert_eq!(process.join().unwrap(), Err(Failure::Cancelled));
    }
    assert!(started.elapsed() < Duration::from_secs(5));
}

#[test]
fn a_program_that_does_not_exist_cannot_start() {
    let request = Request::new("/nowhere/program", &[], Duration::from_secs(1));
    assert!(matches!(run(&request, &Cancellation::default()), Err(Failure::CannotStart(_))));
}

#[test]
fn a_child_that_keeps_the_output_open_does_not_hold_the_result() {
    let started = Instant::now();
    let output = run(&shell("sleep 4 & echo done", 5000), &Cancellation::default()).unwrap();
    assert_eq!(output.code, 0);
    assert!(started.elapsed() < Duration::from_secs(3));
}

#[test]
fn the_log_file_keeps_every_run() {
    let folder = tempfile::tempdir().unwrap();
    let log = folder.path().join("pipeline.log");
    let mut request = shell("echo line; echo problem >&2", 5000);
    request.log_file = Some(log.clone());
    for _ in 0..2 {
        assert_eq!(run(&request, &Cancellation::default()).unwrap().text, "");
    }
    let text = fs::read_to_string(log).unwrap();
    assert_eq!(text.matches("--- ").count(), 2);
    assert_eq!(text.matches("line\nproblem\n").count(), 2);
}

#[test]
fn failures_are_explained() {
    for (failure, expected) in [
        (Failure::CannotStart("no".into()), "the pipeline does not start: no"),
        (Failure::TimedOut(Duration::from_secs(30)), "did not answer in 30 s"),
        (Failure::Cancelled, "cancelled"),
    ] {
        assert_eq!(failure.phrase().english, expected);
    }
}
