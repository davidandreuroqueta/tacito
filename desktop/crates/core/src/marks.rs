use crate::legacy::{self, Kind};
use serde::{Deserialize, Serialize};

pub const NO_TIME: f64 = -1.0;

#[derive(Clone, Debug, PartialEq)]
pub struct ParagraphMarks {
    lines: Vec<String>,
    times: Vec<f64>,
}

#[derive(Serialize, Deserialize)]
struct NotesFile {
    paragraphs: Vec<Paragraph>,
    #[serde(default = "current_version")]
    version: u32,
}

fn current_version() -> u32 {
    1
}

#[derive(Serialize, Deserialize)]
struct Paragraph {
    #[serde(rename = "t")]
    time: f64,
    text: String,
}

impl ParagraphMarks {
    pub fn load(text: &str, json: Option<&[u8]>, at: f64) -> ParagraphMarks {
        let stored: Option<NotesFile> = json
            .and_then(|data| legacy::read(Kind::Notes, data))
            .and_then(|value| serde_json::from_value(value).ok());
        let mut saved = stored.map(|file| file.paragraphs).unwrap_or_default();
        let mut previous = at;
        let lines: Vec<String> = text.split('\n').map(str::to_owned).collect();
        let mut times = Vec::with_capacity(lines.len());
        for line in &lines {
            let known = has_content(line)
                .then(|| saved.iter().position(|paragraph| paragraph.text == *line))
                .flatten();
            if let Some(index) = known {
                previous = saved[index].time;
                times.push(previous);
                saved.drain(..=index);
            } else {
                times.push(if line.is_empty() { NO_TIME } else { previous });
            }
        }
        ParagraphMarks { lines, times }
    }

    pub fn times(&self) -> &[f64] {
        &self.times
    }

    pub fn update(&mut self, text: &str, at: f64) {
        let lines: Vec<String> = text.split('\n').map(str::to_owned).collect();
        if lines == self.lines {
            return;
        }
        let kept = common_lines(&self.lines, &lines);
        let mut times = Vec::with_capacity(lines.len());
        let mut old = 0;
        for (kept_old, kept_new) in kept.into_iter().chain([(self.lines.len(), lines.len())]) {
            let removed = &self.times[old..kept_old];
            for (edit, line) in lines[times.len()..kept_new].iter().enumerate() {
                times.push(inherited_time(line, removed.get(edit).copied(), at));
            }
            if kept_new < lines.len() {
                times.push(self.times[kept_old]);
            }
            old = kept_old + 1;
        }
        self.lines = lines;
        self.times = times;
    }

    pub fn shift(&mut self, seconds: f64) {
        for time in self.times.iter_mut().filter(|time| **time >= 0.0) {
            *time = (*time - seconds).max(0.0);
        }
    }

    pub fn json(&self) -> Vec<u8> {
        let paragraphs = self
            .lines
            .iter()
            .zip(&self.times)
            .filter(|(line, _)| has_content(line))
            .map(|(line, time)| Paragraph { time: (time * 10.0).round() / 10.0, text: line.clone() })
            .collect();
        serde_json::to_vec_pretty(&NotesFile { paragraphs, version: current_version() }).unwrap_or_default()
    }
}

pub fn has_content(text: &str) -> bool {
    !text.trim().is_empty()
}

fn inherited_time(line: &str, replaced: Option<f64>, now: f64) -> f64 {
    if line.is_empty() {
        return NO_TIME;
    }
    replaced.filter(|time| *time >= 0.0).unwrap_or(now)
}

fn common_lines(old: &[String], new: &[String]) -> Vec<(usize, usize)> {
    let start = old.iter().zip(new).take_while(|(left, right)| left == right).count();
    let end = old[start..]
        .iter()
        .rev()
        .zip(new[start..].iter().rev())
        .take_while(|(left, right)| left == right)
        .count();
    let (old_end, new_end) = (old.len() - end, new.len() - end);
    let prefix = (0..start).map(|index| (index, index));
    let middle = longest_common(&old[start..old_end], &new[start..new_end]);
    let middle = middle.into_iter().map(|(left, right)| (left + start, right + start));
    let suffix = (0..end).map(|index| (old_end + index, new_end + index));
    prefix.chain(middle).chain(suffix).collect()
}

fn longest_common(old: &[String], new: &[String]) -> Vec<(usize, usize)> {
    let width = new.len() + 1;
    let mut lengths = vec![0_u32; (old.len() + 1) * width];
    for left in (0..old.len()).rev() {
        for right in (0..new.len()).rev() {
            lengths[left * width + right] = if old[left] == new[right] {
                lengths[(left + 1) * width + right + 1] + 1
            } else {
                lengths[(left + 1) * width + right].max(lengths[left * width + right + 1])
            };
        }
    }
    let mut pairs = Vec::new();
    let (mut left, mut right) = (0, 0);
    while left < old.len() && right < new.len() {
        if old[left] == new[right] {
            pairs.push((left, right));
            left += 1;
            right += 1;
        } else if lengths[(left + 1) * width + right] >= lengths[left * width + right + 1] {
            left += 1;
        } else {
            right += 1;
        }
    }
    pairs
}

#[cfg(test)]
mod tests {
    use super::{NO_TIME, ParagraphMarks};
    use serde_json::{Value, json};

    fn saved(marks: &ParagraphMarks) -> Value {
        serde_json::from_slice(&marks.json()).unwrap()
    }

    #[test]
    fn a_new_line_takes_the_moment_it_was_written() {
        let mut marks = ParagraphMarks::load("", None, 0.0);
        marks.update("First", 5.0);
        marks.update("First\n", 8.0);
        marks.update("First\nSecond", 9.04);
        assert_eq!(marks.times(), [5.0, 9.04]);
        let expected =
            json!({"version": 1, "paragraphs": [{"t": 5.0, "text": "First"}, {"t": 9.0, "text": "Second"}]});
        assert_eq!(saved(&marks), expected);
    }

    #[test]
    fn an_edited_line_keeps_its_first_moment() {
        let mut marks = ParagraphMarks::load("", None, 0.0);
        marks.update("First\nSecond", 5.0);
        marks.update("First\nSecond line", 60.0);
        marks.update("Zero\nFirst\nSecond line", 70.0);
        assert_eq!(marks.times(), [70.0, 5.0, 5.0]);
        marks.update("Zero\n\nSecond line", 80.0);
        assert_eq!(marks.times(), [70.0, NO_TIME, 5.0]);
        marks.update("Second line", 90.0);
        assert_eq!(marks.times(), [5.0]);
    }

    #[test]
    fn stored_moments_come_back_with_their_text() {
        let json = br#"{"paragraphs":[{"t":1.0,"text":"a"},{"t":4.0,"text":"b"}],"version":1}"#;
        let mut marks = ParagraphMarks::load("a\n\nb\nc", Some(json), 9.0);
        assert_eq!(marks.times(), [1.0, NO_TIME, 4.0, 4.0]);
        marks.shift(2.0);
        assert_eq!(marks.times(), [0.0, NO_TIME, 2.0, 2.0]);
        assert_eq!(ParagraphMarks::load("a", Some(b"broken"), 3.0).times(), [3.0]);
    }
}
