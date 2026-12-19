//! The phone's generated black and white covers, for songs and playlists
//! without a picture: vinyl, tiles, a dotted sphere, light bars, a corona,
//! dunes and an orbit, chosen and varied by the song's number.

use std::collections::HashMap;
use std::f32::consts::PI;

use egui::{ColorImage, Context, TextureHandle, TextureOptions};
use rand::{Rng, SeedableRng};
use tiny_skia::{Color, FillRule, Paint, PathBuilder, Pixmap, Rect as SRect, Stroke, Transform};

pub const STYLES: usize = 7;
const PX: u32 = 320;

pub struct Art {
    made: HashMap<(usize, i64), TextureHandle>,
    /// Least recently used first.
    order: Vec<(usize, i64)>,
    /// Covers still allowed to be painted this frame: painting is slow, so a
    /// long list fills in over a few frames instead of freezing one.
    budget: usize,
    blank: Option<TextureHandle>,
}

const KEEP: usize = 240;
const PER_FRAME: usize = 3;

pub fn style_of(seed: i64) -> usize {
    (seed.unsigned_abs() % STYLES as u64) as usize
}

impl Art {
    pub fn new() -> Art {
        Art { made: HashMap::new(), order: vec![], budget: PER_FRAME, blank: None }
    }

    /// Once a frame.
    pub fn new_frame(&mut self) {
        self.budget = PER_FRAME;
    }

    pub fn get(&mut self, ctx: &Context, style: usize, seed: i64) -> TextureHandle {
        let key = (style % STYLES, seed);
        if let Some(t) = self.made.get(&key) {
            let t = t.clone();
            if let Some(i) = self.order.iter().position(|k| *k == key) {
                self.order.remove(i);
            }
            self.order.push(key);
            return t;
        }
        if self.budget == 0 {
            ctx.request_repaint();
            return self.blank.get_or_insert_with(|| ctx.load_texture("art-blank", ColorImage::new([1, 1], vec![egui::Color32::from_gray(14)]), TextureOptions::LINEAR)).clone();
        }
        self.budget -= 1;
        let img = paint(key.0, seed);
        let t = ctx.load_texture(format!("art{}:{seed}", key.0), img, TextureOptions::LINEAR);
        self.made.insert(key, t.clone());
        self.order.push(key);
        if self.order.len() > KEEP {
            let old = self.order.remove(0);
            self.made.remove(&old);
        }
        t
    }
}

fn white() -> Paint<'static> {
    let mut p = Paint::default();
    p.set_color(Color::WHITE);
    p.anti_alias = true;
    p
}

fn black() -> Paint<'static> {
    let mut p = Paint::default();
    p.set_color(Color::BLACK);
    p.anti_alias = true;
    p
}

fn circle(pm: &mut Pixmap, x: f32, y: f32, r: f32, paint: &Paint, stroke: Option<f32>) {
    let Some(path) = PathBuilder::from_circle(x, y, r.max(0.01)) else { return };
    match stroke {
        Some(w) => pm.stroke_path(&path, paint, &Stroke { width: w, ..Default::default() }, Transform::identity(), None),
        None => pm.fill_path(&path, paint, FillRule::Winding, Transform::identity(), None),
    }
}

pub fn paint(style: usize, seed: i64) -> ColorImage {
    let w = PX as f32;
    let mut pm = Pixmap::new(PX, PX).unwrap();
    pm.fill(Color::BLACK);
    let mut r = rand::rngs::StdRng::seed_from_u64((seed as u64).wrapping_mul(7919));
    let wp = white();
    match style {
        0 => {
            // Vinyl.
            let ox = w * (0.5 + (r.random::<f32>() - 0.5) * 0.3);
            let oy = w * 0.56;
            for i in 0..34 {
                let rad = w * (0.21 + i as f32 * 0.022);
                let sw = w * (0.0015 + 0.004 * r.random::<f32>());
                circle(&mut pm, ox, oy, rad, &wp, Some(sw));
            }
            circle(&mut pm, ox, oy, w * 0.185, &wp, None);
            circle(&mut pm, ox, oy, w * 0.185, &black(), Some(w * 0.006));
            circle(&mut pm, ox, oy, w * 0.02, &black(), None);
        }
        1 => {
            // Tiles: a quarter circle from one corner of each cell.
            let cell = w / 4.0;
            for i in 0..16 {
                let (bx, by) = ((i % 4) as f32 * cell, (i / 4) as f32 * cell);
                let corner = r.random_range(0..4);
                let (cx, cy) = match corner {
                    0 => (bx, by),
                    1 => (bx + cell, by),
                    2 => (bx + cell, by + cell),
                    _ => (bx, by + cell),
                };
                let mut pb = PathBuilder::new();
                // A quarter disc: the corner, then an arc across the cell.
                let start = match corner {
                    0 => 0.0,
                    1 => PI * 0.5,
                    2 => PI,
                    _ => PI * 1.5,
                };
                pb.move_to(cx, cy);
                for k in 0..=24 {
                    let a = start + k as f32 / 24.0 * PI * 0.5;
                    pb.line_to(cx + a.cos() * cell, cy + a.sin() * cell);
                }
                pb.close();
                if let Some(path) = pb.finish() {
                    let clip = SRect::from_xywh(bx, by, cell, cell).unwrap();
                    let mut mask = tiny_skia::Mask::new(PX, PX).unwrap();
                    mask.fill_path(&PathBuilder::from_rect(clip), FillRule::Winding, false, Transform::identity());
                    pm.fill_path(&path, &wp, FillRule::Winding, Transform::identity(), Some(&mask));
                }
            }
        }
        2 => {
            // A sphere of dots that grow in the light.
            let n = 42;
            let cell = w / n as f32;
            let (cx, cy, rad) = (w * 0.5, w * 0.5, w * 0.4);
            let (lx, ly) = (-0.5f32, -0.62f32);
            let lz = (1.0 - lx * lx - ly * ly).sqrt();
            for y in 0..n {
                for x in 0..n {
                    let px = (x as f32 + 0.5) * cell;
                    let py = (y as f32 + 0.5) * cell;
                    let dx = (px - cx) / rad;
                    let dy = (py - cy) / rad;
                    let q = dx * dx + dy * dy;
                    if q >= 1.0 {
                        continue;
                    }
                    let nz = (1.0 - q).sqrt();
                    let lit = (dx * lx + dy * ly + nz * lz).max(0.0);
                    let rr = cell * 0.56 * lit.powf(0.75);
                    if rr > 0.15 {
                        circle(&mut pm, px, py, rr, &wp, None);
                    }
                }
            }
        }
        3 => {
            // Light: bars rising from the bottom.
            let mut x = 0.0;
            while x < w {
                let bar = w * (0.012 + r.random::<f32>() * 0.05);
                let top = w * (0.1 + r.random::<f32>() * 0.75);
                if let Some(rect) = SRect::from_xywh(x, top, bar * 0.62, w - top) {
                    pm.fill_rect(rect, &wp, Transform::identity(), None);
                }
                x += bar;
            }
        }
        4 => {
            // Corona: an eclipse among stars.
            for _ in 0..40 {
                let (x, y) = (r.random::<f32>() * w, r.random::<f32>() * w);
                circle(&mut pm, x, y, w * (0.002 + r.random::<f32>() * 0.003), &wp, None);
            }
            circle(&mut pm, w * 0.5, w * 0.47, w * 0.34, &wp, None);
            circle(&mut pm, w * 0.5, w * 0.47, w * 0.305, &black(), None);
        }
        5 => {
            // Dunes under a sun.
            circle(&mut pm, w * (0.3 + r.random::<f32>() * 0.4), w * 0.3, w * 0.09, &wp, None);
            for i in 0..6 {
                let base = w * (0.42 + i as f32 * 0.1);
                let amp = w * (0.06 + 0.02 * i as f32);
                let ph = r.random::<f32>() * 6.0;
                let mut fill = PathBuilder::new();
                let mut crest = PathBuilder::new();
                fill.move_to(0.0, w);
                for s in 0..=60 {
                    let x = w * s as f32 / 60.0;
                    let y = base + amp * (s as f32 / 60.0 * 5.0 + ph).sin() + amp * 0.4 * (s as f32 / 60.0 * 11.0 + ph * 2.0).sin();
                    fill.line_to(x, y);
                    if s == 0 {
                        crest.move_to(x, y);
                    } else {
                        crest.line_to(x, y);
                    }
                }
                fill.line_to(w, w);
                fill.close();
                if let Some(p) = fill.finish() {
                    pm.fill_path(&p, &black(), FillRule::Winding, Transform::identity(), None);
                }
                if let Some(p) = crest.finish() {
                    pm.stroke_path(&p, &wp, &Stroke { width: w * 0.004, ..Default::default() }, Transform::identity(), None);
                }
            }
        }
        _ => {
            // Orbit: a wire sphere at a tilt.
            let tilt = r.random::<f32>() * PI;
            let t = Transform::from_rotate(tilt.to_degrees()).post_translate(w * 0.5, w * 0.5);
            for i in 0..14 {
                let k = (i as f32 / 14.0 * PI).cos().abs().clamp(0.02, 1.0);
                let (ow, oh) = (w * 0.78, w * 0.78 * k);
                if let Some(rect) = SRect::from_xywh(-ow / 2.0, -oh / 2.0, ow, oh) {
                    if let Some(p) = PathBuilder::from_oval(rect) {
                        pm.stroke_path(&p, &wp, &Stroke { width: w * 0.005, ..Default::default() }, t, None);
                    }
                }
            }
            if let Some(p) = PathBuilder::from_circle(0.0, 0.0, w * 0.39) {
                pm.stroke_path(&p, &wp, &Stroke { width: w * 0.008, ..Default::default() }, t, None);
            }
            circle(&mut pm, w * 0.5, w * 0.5, w * 0.03, &wp, None);
        }
    }
    ColorImage::from_rgba_premultiplied([PX as usize, PX as usize], pm.data())
}

#[cfg(test)]
mod tests {
    #[test]
    fn every_style_paints() {
        for s in 0..super::STYLES {
            let img = super::paint(s, 42);
            let lit = img.pixels().iter().filter(|p| p.r() > 128).count();
            assert!(lit > 100, "style {s} is blank");
        }
    }
}

#[cfg(test)]
mod bench {
    #[test]
    fn paint_cost() {
        let t = std::time::Instant::now();
        for s in 0..70i64 {
            let _ = super::paint(super::style_of(s), s);
        }
        eprintln!("ART_MS_PER_COVER {:.2}", t.elapsed().as_secs_f64() * 1000.0 / 70.0);
    }
}
