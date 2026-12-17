#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Adjustment {
    None,
    Silence(u64),
    Discard(u64),
}

#[derive(Clone, Copy, Debug)]
pub struct Aligner {
    origin: f64,
    sample_rate: f64,
    written: u64,
}

const TOLERANCE_S: f64 = 0.08;
const FINE_S: f64 = 0.005;
const FINE_STEP: u64 = 8;

impl Aligner {
    pub fn new(origin: f64, sample_rate: f64) -> Aligner {
        Aligner { origin, sample_rate, written: 0 }
    }

    pub fn adjustment(&self, at: f64) -> Adjustment {
        let drift = self.drift(at);
        let size = drift.unsigned_abs();
        let step = if self.written == 0 || size > self.samples(TOLERANCE_S) {
            size
        } else if size > self.samples(FINE_S) {
            size.min(FINE_STEP)
        } else {
            0
        };
        if step == 0 {
            return Adjustment::None;
        }
        if drift > 0 { Adjustment::Silence(step) } else { Adjustment::Discard(step) }
    }

    pub fn missing_until(&self, end: f64) -> u64 {
        self.drift(end).max(0).unsigned_abs()
    }

    pub fn record(&mut self, samples: u64) {
        self.written += samples;
    }

    pub fn seconds(&self) -> f64 {
        self.written as f64 / self.sample_rate
    }

    fn drift(&self, at: f64) -> i64 {
        ((at - self.origin) * self.sample_rate).round() as i64 - self.written as i64
    }

    fn samples(&self, seconds: f64) -> u64 {
        (seconds * self.sample_rate) as u64
    }
}

#[cfg(test)]
mod tests {
    use super::{Adjustment, Aligner};

    #[test]
    fn gaps_are_filled_and_overlaps_discarded() {
        let mut aligner = Aligner::new(10.0, 48_000.0);
        assert_eq!(aligner.adjustment(10.0), Adjustment::None);
        assert_eq!(aligner.adjustment(11.0), Adjustment::Silence(48_000));
        aligner.record(96_000);
        assert_eq!(aligner.adjustment(11.0), Adjustment::Discard(48_000));
        assert!((aligner.seconds() - 2.0).abs() < 1e-9);
    }

    #[test]
    fn the_first_block_is_placed_exactly() {
        let aligner = Aligner::new(1.0, 48_000.0);
        assert_eq!(aligner.adjustment(1.0), Adjustment::None);
        assert_eq!(aligner.adjustment(1.001), Adjustment::Silence(48));
        assert_eq!(aligner.adjustment(0.999), Adjustment::Discard(48));
    }

    #[test]
    fn a_small_drift_is_corrected_little_by_little() {
        let mut aligner = Aligner::new(0.0, 48_000.0);
        aligner.record(48_000);
        assert_eq!(aligner.adjustment(1.004), Adjustment::None);
        assert_eq!(aligner.adjustment(1.02), Adjustment::Silence(8));
        assert_eq!(aligner.adjustment(0.98), Adjustment::Discard(8));
    }

    #[test]
    fn the_end_is_filled_exactly() {
        let mut aligner = Aligner::new(0.0, 48_000.0);
        aligner.record(47_999);
        assert_eq!(aligner.missing_until(1.0), 1);
        assert_eq!(aligner.missing_until(0.5), 0);
    }
}
