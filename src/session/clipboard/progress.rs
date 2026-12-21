// A monotonic, bounded sampling window. A transfer gets a fresh meter each
// time the clipboard changes. Never estimate throughput from a percentage.
use std::collections::{BTreeMap, VecDeque};
use std::time::{Duration, Instant};

#[repr(C)]
#[derive(Default, Clone, Copy)]
pub struct Progress {
    pub done: u64,
    pub total: u64,
    pub speed: u64,
}

#[derive(Default)]
pub(super) struct Meter {
    total: u64,
    done: u64,
    samples: VecDeque<(Instant, u64)>,
    repaint: Option<Instant>,
    // Explorer may retry a read, ask for just the tail, or interleave files.
    // Merge adjacent spans across the concatenated files in the selection.
    ranges: BTreeMap<u64, u64>,
}
impl Meter {
    pub fn start(&mut self, total: u64) {
        self.start_at(total, Instant::now());
    }
    pub fn start_at(&mut self, total: u64, at: Instant) {
        *self = Self {
            total,
            ..Default::default()
        };
        self.samples.push_back((at, 0));
    }
    pub fn sent(&mut self, mut start: u64, mut end: u64) -> bool {
        if start >= end || end > self.total {
            return false;
        }
        if let Some((&s, &e)) = self.ranges.range(..=start).next_back() {
            if e >= end {
                return false;
            }
            if e >= start {
                start = s;
            }
        }
        let mut covered = 0;
        while let Some((&s, &e)) = self.ranges.range(start..=end).next() {
            covered += e - s;
            end = end.max(e);
            self.ranges.remove(&s);
        }
        self.ranges.insert(start, end);
        self.advance(end - start - covered, Instant::now())
    }
    pub fn received(&mut self, bytes: usize) -> bool {
        self.advance(bytes as u64, Instant::now())
    }
    fn advance(&mut self, bytes: u64, now: Instant) -> bool {
        self.done += bytes;
        if self
            .samples
            .back()
            .is_none_or(|(at, _)| now.duration_since(*at) >= Duration::from_millis(250))
        {
            self.samples.push_back((now, self.done));
            if self.samples.len() > 21 {
                self.samples.pop_front();
            }
        }
        if self.done == self.total
            || self
                .repaint
                .is_none_or(|at| now.duration_since(at) >= Duration::from_millis(180))
        {
            self.repaint = Some(now);
            return true;
        }
        false
    }
    pub fn finished(&self) -> bool {
        self.done == self.total
    }
    pub fn snapshot(&self, now: Instant) -> Progress {
        let mut out = Progress {
            done: self.done,
            total: self.total,
            speed: 0,
        };
        if let Some(&(at, start)) = self
            .samples
            .iter()
            .find(|(at, _)| now.duration_since(*at) <= Duration::from_secs(6))
        {
            let elapsed = now.duration_since(at);
            if elapsed >= Duration::from_millis(150) {
                out.speed = ((self.done - start) as f64 / elapsed.as_secs_f64()).round() as u64;
            }
        }
        out
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn uploads_deduplicate_overlapping_and_retried_ranges() {
        let mut meter = Meter::default();
        let g = 1u64 << 32;
        meter.start(g + 20);
        meter.sent(g, g + 20);
        meter.sent(g, g + 15);
        meter.sent(0, 10);
        assert_eq!(meter.done, 30);
        meter.sent(9, g + 1);
        assert!(meter.finished());
        assert_eq!(meter.ranges.len(), 1);
    }
    #[test]
    fn moving_speed_uses_monotonic_time_and_goes_idle() {
        let mut meter = Meter::default();
        meter.start(1 << 40);
        let t = meter.samples[0].0;
        for i in 1..=80 {
            meter.advance(250_000, t + Duration::from_millis(i * 250));
        }
        assert_eq!(meter.snapshot(t + Duration::from_secs(20)).speed, 1_000_000);
        assert_eq!(meter.snapshot(t + Duration::from_secs(28)).speed, 0);
        meter.start(100);
        assert_eq!(meter.done, 0);
    }
}
