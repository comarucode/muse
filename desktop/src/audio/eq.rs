//! The equalizer. On the phone it is Android's; here it is our own five
//! filters at the same frequencies, with the same ready-made tones.

use serde::{Deserialize, Serialize};

pub const HZ: [f32; 5] = [60.0, 250.0, 1000.0, 4000.0, 12000.0];
pub const RANGE: f32 = 12.0;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize, Default)]
pub enum Tone {
    #[default]
    Flat,
    Bass,
    Vocal,
    Bright,
    Soft,
    Custom,
}

impl Tone {
    pub const ALL: [Tone; 6] = [Tone::Flat, Tone::Bass, Tone::Vocal, Tone::Bright, Tone::Soft, Tone::Custom];

    pub fn label(self) -> &'static str {
        match self {
            Tone::Flat => "Как есть",
            Tone::Bass => "Больше баса",
            Tone::Vocal => "Голос вперёд",
            Tone::Bright => "Ярче",
            Tone::Soft => "Мягче, на ночь",
            Tone::Custom => "Мой звук",
        }
    }

    /// Decibels at a frequency, as on the phone.
    pub fn gain(self, hz: f32) -> f32 {
        match self {
            Tone::Flat | Tone::Custom => 0.0,
            Tone::Bass => if hz < 120.0 { 6.0 } else if hz < 400.0 { 3.5 } else { 0.0 },
            Tone::Vocal => if hz < 150.0 { -2.5 } else if hz < 600.0 { 0.0 } else if hz < 5000.0 { 4.0 } else { 0.0 },
            Tone::Bright => if hz < 1000.0 { 0.0 } else if hz < 5000.0 { 2.0 } else { 5.0 },
            Tone::Soft => if hz < 120.0 { -4.0 } else if hz < 3000.0 { 0.0 } else { -5.0 },
        }
    }

    pub fn bands(self, custom: &[f32; 5]) -> [f32; 5] {
        if self == Tone::Custom {
            *custom
        } else {
            HZ.map(|h| self.gain(h))
        }
    }
}

#[derive(Clone, Copy, Default)]
struct Biquad {
    b0: f32,
    b1: f32,
    b2: f32,
    a1: f32,
    a2: f32,
    z1: [f32; 2],
    z2: [f32; 2],
}

enum Kind {
    LowShelf,
    Peak,
    HighShelf,
}

impl Biquad {
    /// RBJ cookbook coefficients.
    fn design(&mut self, kind: Kind, f: f32, db: f32, rate: f32) {
        let a = 10f32.powf(db / 40.0);
        let w = 2.0 * std::f32::consts::PI * (f / rate).min(0.49);
        let (sn, cs) = w.sin_cos();
        let q = 0.9;
        let alpha = sn / (2.0 * q);
        let (b0, b1, b2, a0, a1, a2) = match kind {
            Kind::Peak => (1.0 + alpha * a, -2.0 * cs, 1.0 - alpha * a, 1.0 + alpha / a, -2.0 * cs, 1.0 - alpha / a),
            Kind::LowShelf => {
                let s = 2.0 * a.sqrt() * alpha;
                (
                    a * ((a + 1.0) - (a - 1.0) * cs + s),
                    2.0 * a * ((a - 1.0) - (a + 1.0) * cs),
                    a * ((a + 1.0) - (a - 1.0) * cs - s),
                    (a + 1.0) + (a - 1.0) * cs + s,
                    -2.0 * ((a - 1.0) + (a + 1.0) * cs),
                    (a + 1.0) + (a - 1.0) * cs - s,
                )
            }
            Kind::HighShelf => {
                let s = 2.0 * a.sqrt() * alpha;
                (
                    a * ((a + 1.0) + (a - 1.0) * cs + s),
                    -2.0 * a * ((a - 1.0) + (a + 1.0) * cs),
                    a * ((a + 1.0) + (a - 1.0) * cs - s),
                    (a + 1.0) - (a - 1.0) * cs + s,
                    2.0 * ((a - 1.0) - (a + 1.0) * cs),
                    (a + 1.0) - (a - 1.0) * cs - s,
                )
            }
        };
        self.b0 = b0 / a0;
        self.b1 = b1 / a0;
        self.b2 = b2 / a0;
        self.a1 = a1 / a0;
        self.a2 = a2 / a0;
    }

    #[inline]
    fn run(&mut self, c: usize, x: f32) -> f32 {
        let y = self.b0 * x + self.z1[c];
        self.z1[c] = self.b1 * x - self.a1 * y + self.z2[c];
        self.z2[c] = self.b2 * x - self.a2 * y;
        y
    }
}

pub struct Equalizer {
    filters: [Biquad; 5],
    gains: [f32; 5],
    rate: f32,
    on: bool,
    /// Headroom so that boosts do not clip.
    pre: f32,
}

impl Equalizer {
    pub fn new() -> Self {
        Equalizer { filters: [Biquad::default(); 5], gains: [0.0; 5], rate: 0.0, on: false, pre: 1.0 }
    }

    pub fn set(&mut self, gains: [f32; 5], rate: f32) {
        if gains == self.gains && rate == self.rate {
            return;
        }
        self.gains = gains;
        self.rate = rate;
        self.on = gains.iter().any(|g| g.abs() > 0.05);
        for (i, f) in self.filters.iter_mut().enumerate() {
            let kind = match i {
                0 => Kind::LowShelf,
                4 => Kind::HighShelf,
                _ => Kind::Peak,
            };
            f.design(kind, HZ[i], gains[i].clamp(-RANGE, RANGE), rate);
        }
        let top = gains.iter().cloned().fold(0.0f32, f32::max);
        self.pre = 10f32.powf(-top * 0.7 / 20.0);
    }

    /// Stereo, interleaved.
    pub fn process(&mut self, buf: &mut [f32]) {
        if !self.on {
            return;
        }
        for frame in buf.chunks_exact_mut(2) {
            for c in 0..2 {
                let mut x = frame[c] * self.pre;
                for f in self.filters.iter_mut() {
                    x = f.run(c, x);
                }
                frame[c] = x;
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn level(eq: &mut Equalizer, hz: f32) -> f32 {
        let rate = 48000.0;
        let mut buf: Vec<f32> = (0..48000)
            .flat_map(|i| {
                let v = (2.0 * std::f32::consts::PI * hz * i as f32 / rate).sin() * 0.25;
                [v, v]
            })
            .collect();
        eq.process(&mut buf);
        let tail = &buf[48000..];
        (tail.iter().map(|x| x * x).sum::<f32>() / tail.len() as f32).sqrt() / (0.25 / 2f32.sqrt())
    }

    #[test]
    fn bass_tone_lifts_bass_not_treble() {
        let mut eq = Equalizer::new();
        eq.set(Tone::Bass.bands(&[0.0; 5]), 48000.0);
        let low = level(&mut eq, 60.0);
        let mut eq2 = Equalizer::new();
        eq2.set(Tone::Bass.bands(&[0.0; 5]), 48000.0);
        let high = level(&mut eq2, 8000.0);
        assert!(low > high * 1.35, "low {low} high {high}");
    }

    #[test]
    fn flat_is_untouched() {
        let mut eq = Equalizer::new();
        eq.set([0.0; 5], 44100.0);
        let mut b = vec![0.5, -0.5, 0.25, 0.1];
        eq.process(&mut b);
        assert_eq!(b, vec![0.5, -0.5, 0.25, 0.1]);
    }
}
