//! Covers from the network: four workers, the newest request first (what is
//! on screen now), two sizes, and a limit on how many stay in memory.

use std::collections::{HashMap, VecDeque};
use std::sync::mpsc::{self, Receiver, Sender};
use std::sync::{Arc, Condvar, Mutex};
use std::thread;

use egui::{ColorImage, Context, TextureHandle, TextureOptions};

#[derive(Clone, Copy, PartialEq, Eq, Hash, Debug)]
pub enum Size {
    Small,
    Big,
}

impl Size {
    fn px(self) -> u32 {
        match self {
            Size::Small => 112,
            Size::Big => 480,
        }
    }
}

enum Slot {
    Waiting,
    Ready(TextureHandle, u64),
    Failed,
}

type Job = (String, Size);
type Done = (String, Size, Option<ColorImage>);

pub struct Images {
    slots: HashMap<(String, Size), Slot>,
    /// The cover's own colour, by address: what the player glows with.
    tints: HashMap<String, egui::Color32>,
    queue: Arc<(Mutex<VecDeque<Job>>, Condvar)>,
    rx: Receiver<Done>,
    frame: u64,
    ctx: Context,
    art: super::art::Art,
}

fn decode(bytes: &[u8], px: u32) -> Option<ColorImage> {
    let img = image::load_from_memory(bytes).ok()?;
    // Square, as covers are shown.
    let (w, h) = (img.width(), img.height());
    let side = w.min(h);
    let img = img.crop_imm((w - side) / 2, (h - side) / 2, side, side);
    let img = if side > px { img.resize_exact(px, px, image::imageops::FilterType::Triangle) } else { img };
    let rgba = img.to_rgba8();
    Some(ColorImage::from_rgba_unmultiplied([rgba.width() as usize, rgba.height() as usize], rgba.as_raw()))
}

impl Images {
    pub fn new(ctx: Context) -> Images {
        let queue: Arc<(Mutex<VecDeque<Job>>, Condvar)> = Arc::new((Mutex::new(VecDeque::new()), Condvar::new()));
        let (tx, rx): (Sender<Done>, Receiver<Done>) = mpsc::channel();
        for n in 0..4 {
            let q = queue.clone();
            let tx = tx.clone();
            let ctx = ctx.clone();
            thread::Builder::new()
                .name(format!("muse-img-{n}"))
                .spawn(move || loop {
                    let job = {
                        let mut g = q.0.lock().unwrap();
                        loop {
                            if let Some(j) = g.pop_front() {
                                break j;
                            }
                            g = q.1.wait(g).unwrap();
                        }
                    };
                    let img = crate::net::get_bytes(&job.0, 8 * 1024 * 1024).ok().and_then(|b| decode(&b, job.1.px()));
                    if tx.send((job.0, job.1, img)).is_err() {
                        return;
                    }
                    ctx.request_repaint();
                })
                .unwrap();
        }
        Images { slots: HashMap::new(), tints: HashMap::new(), queue, rx, frame: 0, ctx, art: super::art::Art::new() }
    }

    /// Once a frame: takes in what arrived and lets old pictures go.
    pub fn tick(&mut self) {
        self.frame += 1;
        self.art.new_frame();
        while let Ok((url, size, img)) = self.rx.try_recv() {
            if let Some(i) = &img {
                if !self.tints.contains_key(&url) {
                    self.tints.insert(url.clone(), tint_of(i));
                }
            }
            let slot = match img {
                Some(img) => Slot::Ready(self.ctx.load_texture(format!("{size:?}:{url}"), img, TextureOptions::LINEAR), self.frame),
                None => Slot::Failed,
            };
            self.slots.insert((url, size), slot);
        }
        if self.slots.len() > 400 && self.frame % 120 == 0 {
            let mut used: Vec<(u64, (String, Size))> = self
                .slots
                .iter()
                .filter_map(|(k, v)| if let Slot::Ready(_, f) = v { Some((*f, k.clone())) } else { None })
                .collect();
            used.sort_by_key(|x| x.0);
            for (_, k) in used.into_iter().take(150) {
                self.slots.remove(&k);
            }
        }
        // Requests nobody looked at for a while are dropped.
        // Their slots go too, so they are asked for again when seen again.
        let mut q = self.queue.0.lock().unwrap();
        while q.len() > 64 {
            if let Some(job) = q.pop_back() {
                if matches!(self.slots.get(&job), Some(Slot::Waiting)) {
                    self.slots.remove(&job);
                }
            }
        }
    }

    /// The phone's generated artwork for [seed].
    pub fn generated(&mut self, seed: i64) -> TextureHandle {
        let ctx = self.ctx.clone();
        self.art.get(&ctx, super::art::style_of(seed), seed)
    }

    pub fn generated_style(&mut self, style: usize, seed: i64) -> TextureHandle {
        let ctx = self.ctx.clone();
        self.art.get(&ctx, style, seed)
    }

    /// The cover's colour once the picture has arrived.
    pub fn tint(&self, url: &str) -> Option<egui::Color32> {
        self.tints.get(url).copied()
    }

    pub fn get(&mut self, url: &str, size: Size) -> Option<TextureHandle> {
        let key = (url.to_string(), size);
        match self.slots.get_mut(&key) {
            Some(Slot::Ready(t, f)) => {
                *f = self.frame;
                Some(t.clone())
            }
            Some(Slot::Waiting) | Some(Slot::Failed) => {
                // A big picture can stand in with the small one meanwhile.
                if size == Size::Big {
                    if let Some(Slot::Ready(t, _)) = self.slots.get(&(url.to_string(), Size::Small)) {
                        return Some(t.clone());
                    }
                }
                None
            }
            None => {
                self.slots.insert(key, Slot::Waiting);
                let mut q = self.queue.0.lock().unwrap();
                q.push_front((url.to_string(), size));
                self.queue.1.notify_one();
                None
            }
        }
    }
}

/// The colour a cover is remembered by: its pixels averaged, the vivid ones
/// counting most, then brought to one brightness so that a dark cover still
/// glows and a white one does not blind.
fn tint_of(img: &ColorImage) -> egui::Color32 {
    let (mut r, mut g, mut b, mut w) = (0.0f32, 0.0f32, 0.0f32, 0.0f32);
    for p in img.pixels().iter().step_by(7) {
        let (pr, pg, pb) = (p.r() as f32, p.g() as f32, p.b() as f32);
        let max = pr.max(pg).max(pb);
        let min = pr.min(pg).min(pb);
        let sat = if max > 0.0 { (max - min) / max } else { 0.0 };
        // Near-black and near-white say little about the cover.
        let weight = 0.05 + sat * sat * 3.0 * if max < 30.0 || min > 235.0 { 0.2 } else { 1.0 };
        r += pr * weight;
        g += pg * weight;
        b += pb * weight;
        w += weight;
    }
    if w <= 0.0 {
        return egui::Color32::from_gray(60);
    }
    let (r, g, b) = (r / w, g / w, b / w);
    let max = r.max(g).max(b).max(1.0);
    let k = 150.0 / max;
    let c = |v: f32| (v * k).clamp(0.0, 255.0) as u8;
    egui::Color32::from_rgb(c(r), c(g), c(b))
}
