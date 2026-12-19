//! Pieces every page uses: icons, buttons, covers, the song table.

use std::collections::HashSet;

use egui::emath::TSTransform;
use egui::{Align, Color32, CornerRadius, FontFamily, FontId, Layout, Rect, RichText, Sense, Stroke, Ui, Vec2};

use super::images::{Images, Size};
use super::theme::*;
use crate::model::Track;

pub mod ic {
    pub const PLAY: char = '\u{e3d0}';
    pub const PAUSE: char = '\u{e39e}';
    pub const PREV: char = '\u{e5a4}';
    pub const NEXT: char = '\u{e5a6}';
    pub const SHUFFLE: char = '\u{e422}';
    pub const REPEAT: char = '\u{e3f6}';
    pub const REPEAT_ONE: char = '\u{e3f8}';
    pub const HEART: char = '\u{e2a8}';
    pub const VOL_HIGH: char = '\u{e44a}';
    pub const VOL_LOW: char = '\u{e44c}';
    pub const VOL_OFF: char = '\u{e45c}';
    pub const SEARCH: char = '\u{e30c}';
    pub const HOME: char = '\u{e2c2}';
    pub const QUEUE: char = '\u{e6ac}';
    pub const LYRICS: char = '\u{e660}';
    pub const EQ: char = '\u{e434}';
    pub const GEAR: char = '\u{e272}';
    pub const PLUS: char = '\u{e3d4}';
    pub const MORE: char = '\u{e1fe}';
    pub const X: char = '\u{e4f6}';
    pub const IMPORT: char = '\u{e61e}';
    pub const LINK: char = '\u{e2e2}';
    pub const NOTES: char = '\u{e340}';
    pub const PLAYLIST: char = '\u{e6aa}';
    pub const TIMER: char = '\u{e492}';
    pub const SPEAKER: char = '\u{ea08}';
    pub const EXPORT: char = '\u{eaf0}';
    pub const TRASH: char = '\u{e4a6}';
    pub const PENCIL: char = '\u{e3b4}';
    pub const FOLDER: char = '\u{e256}';
    pub const WAVE: char = '\u{e802}';
    pub const BACK: char = '\u{e138}';
    pub const OUT: char = '\u{e5de}';
    pub const HISTORY: char = '\u{e1a0}';
    pub const COPY: char = '\u{e1ca}';
    pub const NOTE: char = '\u{e33c}';
    pub const VINYL: char = '\u{ecac}';
    pub const CHECK: char = '\u{e182}';
    pub const WARN: char = '\u{e4e0}';
    pub const USER: char = '\u{e4c2}';
    pub const DISC: char = '\u{e564}';
    pub const FILE: char = '\u{ea20}';
    pub const PALETTE: char = '\u{e6c8}';
    pub const LIBRARY: char = '\u{e758}';
    pub const HEADPHONES: char = '\u{e2a6}';
    pub const MOON: char = '\u{e330}';
    pub const REFRESH: char = '\u{e036}';
}

pub fn icon_text(c: char, size: f32, fill: bool) -> RichText {
    RichText::new(c.to_string()).font(FontId::new(size, FontFamily::Name(if fill { "ph-fill" } else { "ph" }.into())))
}

pub fn icon_font(size: f32, fill: bool) -> FontId {
    FontId::new(size, FontFamily::Name(if fill { "ph-fill" } else { "ph" }.into()))
}

// ---------------------------------------------------------------- motion

/// How far along an entrance is: faded in and slid up, as the phone's
/// Reveal does (650 ms, ease out cubic, each item a little after the last).
#[derive(Clone, Copy)]
pub struct Fx {
    pub a: f32,
    pub dy: f32,
}

impl Fx {
    pub const DONE: Fx = Fx { a: 1.0, dy: 0.0 };
}

pub fn ease_out_cubic(t: f32) -> f32 {
    1.0 - (1.0 - t.clamp(0.0, 1.0)).powi(3)
}

pub fn ease_out_back(t: f32) -> f32 {
    let t = t.clamp(0.0, 1.0);
    let c1 = 1.70158;
    let c3 = c1 + 1.0;
    1.0 + c3 * (t - 1.0).powi(3) + c1 * (t - 1.0).powi(2)
}

/// The entrance of item [i] on a page shown since [since] (seconds).
pub fn fx(ui: &Ui, since: f64, i: usize) -> Fx {
    let now = ui.input(|inp| inp.time);
    let t = (((now - since) as f32) - i.min(14) as f32 * 0.045) / 0.65;
    if t >= 1.0 {
        return Fx::DONE;
    }
    ui.ctx().request_repaint();
    let e = ease_out_cubic(t.max(0.0));
    Fx { a: e, dy: (1.0 - e) * 22.0 }
}

/// Draws [add] faded and shifted by [fx]; the layout stays where it is.
pub fn appear<R>(ui: &mut Ui, fx: Fx, add: impl FnOnce(&mut Ui) -> R) -> R {
    if fx.a >= 1.0 {
        return add(ui);
    }
    ui.with_visual_transform(TSTransform::from_translation(Vec2::new(0.0, fx.dy)), |ui| {
        ui.multiply_opacity(fx.a);
        add(ui)
    })
    .inner
}

/// The hover and press depth of a pressable thing: 1 at rest.
pub fn press_scale(ui: &Ui, resp: &egui::Response, hover: f32, press: f32) -> f32 {
    let h = ui.ctx().animate_bool_with_time(resp.id.with("h"), resp.hovered(), 0.18);
    let p = ui.ctx().animate_bool_with_time(resp.id.with("p"), resp.is_pointer_button_down_on(), 0.1);
    1.0 + h * (hover - 1.0) + p * (press - 1.0)
}

// ---------------------------------------------------------------- shapes

/// A rounded rectangle of frosted glass: dark, see-through, a light rim on
/// top and a soft shadow under it.
pub fn glass(p: &egui::Painter, rect: Rect, radius: u8, shadow: bool) {
    let r = CornerRadius::same(radius);
    if shadow {
        let s = egui::Shadow { offset: [0, 12], blur: 40, spread: 0, color: Color32::from_black_alpha(190) };
        p.add(s.as_shape(rect, r));
    }
    p.rect_filled(rect, r, GLASS);
    // The rim: brighter along the top edge, as light catches glass.
    let top = Rect::from_min_max(rect.min, egui::pos2(rect.max.x, rect.min.y + (rect.height() * 0.5).min(60.0)));
    let clip = p.with_clip_rect(top.intersect(p.clip_rect()));
    clip.rect_stroke(rect, r, Stroke::new(1.0, Color32::from_white_alpha(34)), egui::StrokeKind::Inside);
    p.rect_stroke(rect, r, Stroke::new(1.0, Color32::from_white_alpha(12)), egui::StrokeKind::Inside);
}

/// Text with letter spacing, painted at [pos] by [align].
pub fn text(p: &egui::Painter, pos: egui::Pos2, align: egui::Align2, s: &str, font: FontId, color: Color32, spacing: f32) -> Rect {
    let g = p.layout_job(job(s, font, color, spacing));
    let rect = align.anchor_size(pos, g.size());
    p.galley(rect.min, g, color);
    rect
}

/// Text drawn only as an outline, as the phone's chart numbers are.
pub fn outlined(p: &egui::Painter, pos: egui::Pos2, align: egui::Align2, s: &str, font: FontId, color: Color32, bg: Color32, w: f32) {
    let g = p.layout_job(job(s, font.clone(), color, -1.5));
    let rect = align.anchor_size(pos, g.size());
    let steps = 16;
    for k in 0..steps {
        let a = k as f32 / steps as f32 * std::f32::consts::TAU;
        p.galley(rect.min + Vec2::angled(a) * w, g.clone(), color);
    }
    let inner = p.layout_job(job(s, font, bg, -1.5));
    p.galley(rect.min, inner, bg);
}

/// Bars that dance on the row that plays.
pub fn eq_bars(p: &egui::Painter, centre: egui::Pos2, h: f32, color: Color32, t: f64, moving: bool) {
    let w = h * 0.16;
    let gap = h * 0.12;
    for k in 0..4 {
        let ph = [0.0, 1.7, 0.9, 2.6][k];
        let sp = [6.1, 7.7, 5.3, 8.9][k];
        let v = if moving { 0.3 + 0.7 * (0.5 + 0.5 * (t as f32 * sp + ph).sin()) * (0.6 + 0.4 * (t as f32 * sp * 0.37 + ph * 2.0).sin().abs()) } else { [0.4, 0.7, 0.5, 0.3][k] };
        let bh = h * v.clamp(0.15, 1.0);
        let x = centre.x + (k as f32 - 1.5) * (w + gap);
        let r = Rect::from_min_max(egui::pos2(x - w / 2.0, centre.y + h / 2.0 - bh), egui::pos2(x + w / 2.0, centre.y + h / 2.0));
        p.rect_filled(r, CornerRadius::same((w / 2.0) as u8), color);
    }
}

/// A play sign that morphs into a pause sign: [k] 0 is play, 1 is pause.
pub fn play_glyph(p: &egui::Painter, c: egui::Pos2, size: f32, k: f32, color: Color32) {
    let lerp = |a: [f32; 2], b: [f32; 2]| egui::pos2(c.x + (a[0] + (b[0] - a[0]) * k) * size, c.y + (a[1] + (b[1] - a[1]) * k) * size);
    let left_play = [[-0.34, -0.5], [0.12, -0.24], [0.12, 0.24], [-0.34, 0.5]];
    let left_pause = [[-0.38, -0.44], [-0.1, -0.44], [-0.1, 0.44], [-0.38, 0.44]];
    let right_play = [[0.12, -0.24], [0.52, 0.0], [0.52, 0.0], [0.12, 0.24]];
    let right_pause = [[0.1, -0.44], [0.38, -0.44], [0.38, 0.44], [0.1, 0.44]];
    for (a, b) in [(left_play, left_pause), (right_play, right_pause)] {
        let pts: Vec<egui::Pos2> = (0..4).map(|i| lerp(a[i], b[i])).collect();
        p.add(egui::Shape::convex_polygon(pts.clone(), color, Stroke::NONE));
        // A hairline of the same colour rounds the edges a little.
        p.add(egui::Shape::closed_line(pts, Stroke::new(size * 0.05, color)));
    }
}

/// The big white round play button. Returns its response.
pub fn round_play(ui: &mut Ui, id: impl std::hash::Hash + std::fmt::Debug, centre: egui::Pos2, d: f32, playing: bool, busy: bool) -> egui::Response {
    let rect = Rect::from_center_size(centre, Vec2::splat(d));
    let resp = ui.interact(rect, ui.id().with(("round-play", id)), Sense::click()).on_hover_cursor(egui::CursorIcon::PointingHand);
    let s = press_scale(ui, &resp, 1.06, 0.92);
    let k = ui.ctx().animate_bool_with_time_and_easing(resp.id.with("morph"), playing, 0.28, egui::emath::easing::cubic_in_out);
    let a = accent_color();
    let p = ui.painter();
    p.circle_filled(centre, d / 2.0 * s + 10.0, a.gamma_multiply(0.06 * s));
    p.circle_filled(centre, d / 2.0 * s, a);
    play_glyph(p, centre + Vec2::new(d * 0.02 * (1.0 - k), 0.0), d * 0.34 * s, k, on_accent(a));
    if busy {
        let t = ui.input(|i| i.time) as f32;
        let pts: Vec<egui::Pos2> = (0..28).map(|j| centre + Vec2::angled(t * 5.0 + j as f32 / 28.0 * 4.0) * (d / 2.0 * s + 5.0)).collect();
        p.add(egui::Shape::line(pts, Stroke::new(2.0, a.gamma_multiply(0.8))));
        ui.ctx().request_repaint();
    }
    resp
}

/// A round icon button without a box; brighter on hover.
pub fn icon_button(ui: &mut Ui, c: char, size: f32, on: bool, tip: &str) -> egui::Response {
    icon_button_fill(ui, c, size, on, false, tip)
}

pub fn icon_button_fill(ui: &mut Ui, c: char, size: f32, on: bool, fill: bool, tip: &str) -> egui::Response {
    let side = size + 16.0;
    let (rect, resp) = ui.allocate_exact_size(Vec2::splat(side), Sense::click());
    paint_icon_button(ui, &resp, rect, c, size, on, fill);
    let resp = resp.on_hover_cursor(egui::CursorIcon::PointingHand);
    if tip.is_empty() {
        resp
    } else {
        resp.on_hover_text(tip)
    }
}

pub fn paint_icon_button(ui: &Ui, resp: &egui::Response, rect: Rect, c: char, size: f32, on: bool, fill: bool) {
    let h = ui.ctx().animate_bool_with_time(resp.id.with("hov"), resp.hovered(), 0.15);
    let color = if on { accent(ui) } else { lerp_color(DIM, TEXT, h) };
    if h > 0.0 {
        ui.painter().circle_filled(rect.center(), rect.width() / 2.0, Color32::from_white_alpha((14.0 * h) as u8));
    }
    let s = press_scale(ui, resp, 1.0, 0.86);
    ui.painter().text(rect.center(), egui::Align2::CENTER_CENTER, c.to_string(), icon_font(size * s, fill || on), color);
}

pub fn lerp_color(a: Color32, b: Color32, t: f32) -> Color32 {
    let t = t.clamp(0.0, 1.0);
    let l = |x: u8, y: u8| (x as f32 + (y as f32 - x as f32) * t) as u8;
    Color32::from_rgba_premultiplied(l(a.r(), b.r()), l(a.g(), b.g()), l(a.b(), b.b()), l(a.a(), b.a()))
}

/// The pill buttons: white for the main action, glass for the rest.
pub fn pill(ui: &mut Ui, icon: Option<char>, label: &str, primary: bool) -> egui::Response {
    let font = font(14.5, 600);
    let galley = ui.painter().layout_no_wrap(label.to_string(), font.clone(), TEXT);
    let w = galley.size().x + if icon.is_some() { 56.0 } else { 36.0 };
    let (rect, resp) = ui.allocate_exact_size(Vec2::new(w, 42.0), Sense::click());
    let s = press_scale(ui, &resp, 1.03, 0.95);
    let h = ui.ctx().animate_bool_with_time(resp.id.with("hov"), resp.hovered(), 0.15);
    let r = Rect::from_center_size(rect.center(), rect.size() * s);
    let p = ui.painter();
    let fg = if primary {
        let a = accent(ui);
        p.rect_filled(r, CornerRadius::same(21), lerp_color(a, a.gamma_multiply(0.86), h));
        on_accent(a)
    } else {
        p.rect_filled(r, CornerRadius::same(21), lerp_color(CARD, HOVER2, h));
        p.rect_stroke(r, CornerRadius::same(21), Stroke::new(1.0, Color32::from_white_alpha(14)), egui::StrokeKind::Inside);
        TEXT
    };
    let mut x = r.left() + 18.0;
    if let Some(c) = icon {
        p.text(egui::pos2(x + 9.0, r.center().y), egui::Align2::CENTER_CENTER, c.to_string(), icon_font(18.0, true), fg);
        x += 26.0;
    }
    p.text(egui::pos2(x, r.center().y), egui::Align2::LEFT_CENTER, label, font, fg);
    resp.on_hover_cursor(egui::CursorIcon::PointingHand)
}

/// A small chip, filled when chosen.
pub fn chip(ui: &mut Ui, label: &str, on: bool) -> egui::Response {
    let font = font(13.5, if on { 600 } else { 500 });
    let gw = ui.painter().layout_no_wrap(label.to_string(), font.clone(), TEXT).size().x;
    let (rect, resp) = ui.allocate_exact_size(Vec2::new(gw + 30.0, 34.0), Sense::click());
    let k = ui.ctx().animate_bool_with_time(resp.id.with("on"), on, 0.2);
    let h = ui.ctx().animate_bool_with_time(resp.id.with("hov"), resp.hovered(), 0.15);
    let a = accent(ui);
    let p = ui.painter();
    let bg = lerp_color(lerp_color(CARD, HOVER2, h), a, k);
    p.rect_filled(rect, CornerRadius::same(17), bg);
    if k < 1.0 {
        p.rect_stroke(rect, CornerRadius::same(17), Stroke::new(1.0, Color32::from_white_alpha((14.0 * (1.0 - k)) as u8)), egui::StrokeKind::Inside);
    }
    p.text(rect.center(), egui::Align2::CENTER_CENTER, label, font, lerp_color(TEXT, on_accent(a), k));
    resp.on_hover_cursor(egui::CursorIcon::PointingHand)
}

// ---------------------------------------------------------------- covers

pub fn cover(ui: &mut Ui, images: &mut Images, t: Option<&Track>, side: f32, radius: u8, big: bool) -> egui::Response {
    let (rect, resp) = ui.allocate_exact_size(Vec2::splat(side), Sense::click());
    paint_cover(ui, images, t, rect, radius, big);
    resp
}

/// A cover: the song's picture, or the phone's generated artwork while it
/// loads or when there is none.
pub fn paint_cover(ui: &Ui, images: &mut Images, t: Option<&Track>, rect: Rect, radius: u8, big: bool) {
    let seed = t.map(|t| t.id).unwrap_or(7);
    paint_cover_seed(ui, images, t.and_then(|t| t.art.as_deref()), seed, rect, radius, big);
}

pub fn paint_cover_seed(ui: &Ui, images: &mut Images, art: Option<&str>, seed: i64, rect: Rect, radius: u8, big: bool) {
    let tex = art.and_then(|u| images.get(u, if big { Size::Big } else { Size::Small }));
    let r = CornerRadius::same(radius);
    match tex {
        Some(tex) => {
            egui::Image::new((tex.id(), rect.size())).corner_radius(r).paint_at(ui, rect);
        }
        None => {
            let tex = images.generated(seed);
            egui::Image::new((tex.id(), rect.size())).corner_radius(r).paint_at(ui, rect);
        }
    }
    ui.painter().rect_stroke(rect, r, Stroke::new(1.0, Color32::from_white_alpha(16)), egui::StrokeKind::Inside);
}

/// What a click in a song list asks for; the app carries it out.
#[derive(Clone)]
pub enum Act {
    Play(Vec<Track>, usize),
    PlayNext(Track),
    Enqueue(Vec<Track>),
    Like(Track),
    AddTo(u64, Vec<Track>),
    NewPlaylist(Vec<Track>),
    RemoveFrom(u64, usize),
    MoveIn(u64, usize, usize),
    RemoveLocal(i64),
    Artist(String, String),
    Album(String, String),
    CopyLink(Track),
    Radio(Track),
    Jump(usize),
    Dequeue(usize),
    /// Pause or resume the song that is already playing.
    Toggle,
}

pub struct RowCtx<'a> {
    pub liked: &'a HashSet<i64>,
    pub playing: Option<i64>,
    pub playlists: &'a [(u64, String)],
    /// The playlist being shown, for «Убрать из плейлиста».
    pub in_playlist: Option<u64>,
    pub local: bool,
    /// When the page appeared, for the rows' entrance.
    pub since: f64,
    pub time: f64,
    /// Whether the song that plays is moving, for its bars.
    pub moving: bool,
}

pub fn add_menu(ui: &mut Ui, tracks: &[Track], rc: &RowCtx, out: &mut Option<Act>) {
    ui.menu_button("Добавить в плейлист", |ui| {
        if ui.button("Новый плейлист…").clicked() {
            *out = Some(Act::NewPlaylist(tracks.to_vec()));
            ui.close();
        }
        if !rc.playlists.is_empty() {
            ui.separator();
        }
        egui::ScrollArea::vertical().max_height(320.0).show(ui, |ui| {
            for (id, name) in rc.playlists {
                if Some(*id) == rc.in_playlist {
                    continue;
                }
                if ui.button(name).clicked() {
                    *out = Some(Act::AddTo(*id, tracks.to_vec()));
                    ui.close();
                }
            }
        });
    });
}

fn track_menu(ui: &mut Ui, list: &[Track], i: usize, rc: &RowCtx, out: &mut Option<Act>) {
    let t = &list[i];
    ui.set_min_width(220.0);
    if ui.button("Слушать").clicked() {
        *out = Some(Act::Play(list.to_vec(), i));
        ui.close();
    }
    if ui.button("Играть следующей").clicked() {
        *out = Some(Act::PlayNext(t.clone()));
        ui.close();
    }
    if ui.button("В конец очереди").clicked() {
        *out = Some(Act::Enqueue(vec![t.clone()]));
        ui.close();
    }
    if !t.is_local() && ui.button("Радио по треку").clicked() {
        *out = Some(Act::Radio(t.clone()));
        ui.close();
    }
    ui.separator();
    let liked = rc.liked.contains(&t.id);
    if ui.button(if liked { "Убрать из любимого" } else { "В любимое" }).clicked() {
        *out = Some(Act::Like(t.clone()));
        ui.close();
    }
    add_menu(ui, std::slice::from_ref(t), rc, out);
    if let Some(p) = rc.in_playlist {
        if i > 0 && ui.button("Выше").clicked() {
            *out = Some(Act::MoveIn(p, i, i - 1));
            ui.close();
        }
        if i + 1 < list.len() && ui.button("Ниже").clicked() {
            *out = Some(Act::MoveIn(p, i, i + 1));
            ui.close();
        }
        if ui.button("Убрать из плейлиста").clicked() {
            *out = Some(Act::RemoveFrom(p, i));
            ui.close();
        }
    }
    if rc.local && ui.button("Убрать из «Моих файлов»").clicked() {
        *out = Some(Act::RemoveLocal(t.id));
        ui.close();
    }
    ui.separator();
    for (name, key) in &t.credits {
        if ui.button(format!("Исполнитель: {name}")).clicked() {
            *out = Some(Act::Artist(name.clone(), key.clone()));
            ui.close();
        }
    }
    if let (Some(id), Some(name)) = (&t.release_id, &t.release_name) {
        if id.starts_with("MPRE") && ui.button(format!("Альбом: {name}")).clicked() {
            *out = Some(Act::Album(id.clone(), name.clone()));
            ui.close();
        }
    }
    if !t.is_local() && ui.button("Скопировать ссылку").clicked() {
        *out = Some(Act::CopyLink(t.clone()));
        ui.close();
    }
}

pub fn elide(ui: &Ui, text: &str, font: &FontId, width: f32) -> String {
    let full = ui.painter().layout_no_wrap(text.to_string(), font.clone(), TEXT).size().x;
    if full <= width {
        return text.to_string();
    }
    let chars: Vec<char> = text.chars().collect();
    let (mut lo, mut hi) = (0usize, chars.len());
    while lo < hi {
        let mid = (lo + hi).div_ceil(2);
        let s: String = chars[..mid].iter().collect::<String>() + "…";
        if ui.painter().layout_no_wrap(s, font.clone(), TEXT).size().x <= width {
            lo = mid;
        } else {
            hi = mid - 1;
        }
    }
    chars[..lo].iter().collect::<String>().trim_end().to_string() + "…"
}

pub const ROW: f32 = 64.0;

/// The song list, as on the phone: cover, title, «artist · 3:07», a heart;
/// bars dance on the one that plays. Double click plays, right click or
/// «⋯» opens the menu.
pub fn track_table(ui: &mut Ui, images: &mut Images, list: &[Track], rc: &RowCtx, id: &str, out: &mut Option<Act>) {
    let wide = ui.available_width() > 820.0;
    egui::ScrollArea::vertical().id_salt(id).auto_shrink([false, false]).show_rows(ui, ROW, list.len(), |ui, range| {
        for i in range {
            let f = fx(ui, rc.since, i);
            appear(ui, f, |ui| row(ui, images, list, i, rc, wide, out));
        }
        ui.add_space(16.0);
    });
}

pub fn row(ui: &mut Ui, images: &mut Images, list: &[Track], i: usize, rc: &RowCtx, wide: bool, out: &mut Option<Act>) {
    let t = &list[i];
    let w = ui.available_width();
    let (full, resp) = ui.allocate_exact_size(Vec2::new(w, ROW), Sense::click());
    let rect = full.shrink2(Vec2::new(6.0, 3.0));
    let playing = rc.playing == Some(t.id);
    let hovered = resp.hovered() || resp.context_menu_opened();
    let h = ui.ctx().animate_bool_with_time(resp.id.with("hov"), hovered, 0.14);
    let p = ui.painter();
    if h > 0.0 || playing {
        let k = if playing { 0.9f32.max(h) } else { h };
        p.rect_filled(rect, CornerRadius::same(14), Color32::from_white_alpha((if playing { 12.0 } else { 9.0 } * k) as u8));
    }
    let dim = if t.locked { FAINT } else { DIM };
    let cy = rect.center().y;
    // The number, a play sign on hover, or the dancing bars.
    let num = Rect::from_center_size(egui::pos2(rect.left() + 20.0, cy), Vec2::splat(26.0));
    if playing && hovered && !t.locked {
        // On the playing row the number turns into pause / play for it.
        play_glyph(p, num.center() + Vec2::new(if rc.moving { 0.0 } else { 1.0 }, 0.0), 13.0, if rc.moving { 1.0 } else { 0.0 }, accent(ui));
    } else if playing {
        eq_bars(p, num.center(), 15.0, accent(ui), rc.time, rc.moving);
    } else if hovered && !t.locked {
        play_glyph(p, num.center() + Vec2::new(1.0, 0.0), 13.0, 0.0, TEXT);
    } else {
        p.text(num.center(), egui::Align2::CENTER_CENTER, (i + 1).to_string(), font(13.0, 500), FAINT);
    }
    let cov = Rect::from_min_size(egui::pos2(rect.left() + 42.0, cy - 24.0), Vec2::splat(48.0));
    paint_cover(ui, images, Some(t), cov, 10, false);
    let p = ui.painter();
    let title_x = cov.right() + 14.0;
    let right_edge = rect.right() - 14.0;
    let has_album = t.release_name.as_deref().is_some_and(|a| !a.is_empty());
    let title_w = if wide && has_album { rect.width() * 0.5 - (title_x - rect.left()) - 16.0 } else if wide { rect.width() * 0.77 - (title_x - rect.left()) - 16.0 } else { right_edge - title_x - 96.0 };
    let tf = font(15.5, if playing { 700 } else { 500 });
    let af = font(13.0, 400);
    let main = if t.locked { FAINT } else { TEXT };
    p.text(egui::pos2(title_x, cy - 10.0), egui::Align2::LEFT_CENTER, elide(ui, &t.title, &tf, title_w), tf, main);
    let mut sub = t.artist.clone();
    if t.seconds > 0 {
        sub = format!("{sub} · {}", t.length());
    }
    if t.locked {
        sub = format!("{sub} · недоступен");
    }
    p.text(egui::pos2(title_x, cy + 10.0), egui::Align2::LEFT_CENTER, elide(ui, &sub, &af, title_w), af.clone(), dim);
    if wide {
        let ax = rect.left() + rect.width() * 0.5;
        let album = t.release_name.clone().unwrap_or_default();
        p.text(egui::pos2(ax, cy), egui::Align2::LEFT_CENTER, elide(ui, &album, &af, rect.width() * 0.24), af.clone(), dim);
        let src = t.source().to_string();
        p.text(egui::pos2(rect.left() + rect.width() * 0.77, cy), egui::Align2::LEFT_CENTER, elide(ui, &src, &font(12.0, 500), rect.width() * 0.1), font(12.0, 500), FAINT);
    }
    // Heart and more.
    let liked = rc.liked.contains(&t.id);
    let more = Rect::from_center_size(egui::pos2(right_edge - 10.0, cy), Vec2::splat(30.0));
    let heart = Rect::from_center_size(egui::pos2(right_edge - 46.0, cy), Vec2::splat(30.0));
    if !t.locked {
        let hr = ui.interact(heart, ui.id().with(("heart", t.id, i)), Sense::click());
        if hovered || liked || hr.hovered() {
            let col = if liked { accent(ui) } else if hr.hovered() { TEXT } else { DIM };
            let s = press_scale(ui, &hr, 1.12, 0.8);
            ui.painter().text(heart.center(), egui::Align2::CENTER_CENTER, ic::HEART.to_string(), icon_font(19.0 * s, liked), col);
        }
        if hr.clicked() {
            *out = Some(Act::Like(t.clone()));
            return;
        }
        let mr = ui.interact(more, ui.id().with(("more", t.id, i)), Sense::click());
        if hovered || mr.hovered() {
            ui.painter().text(more.center(), egui::Align2::CENTER_CENTER, ic::MORE.to_string(), icon_font(20.0, false), if mr.hovered() { TEXT } else { DIM });
        }
        egui::Popup::menu(&mr).show(|ui| track_menu(ui, list, i, rc, out));
        let num_hit = ui.interact(num.expand(6.0), ui.id().with(("num", t.id, i)), Sense::click());
        if playing {
            // The song is already on: a double click must not start it over.
            if num_hit.clicked() || (resp.double_clicked() && !rc.moving) {
                *out = Some(Act::Toggle);
            }
        } else if num_hit.clicked() || resp.double_clicked() {
            *out = Some(Act::Play(list.to_vec(), i));
        }
        resp.context_menu(|ui| track_menu(ui, list, i, rc, out));
    }
}

/// A square card with a cover and two lines, for shelves: the cover lifts a
/// little under the mouse and a play button rises in its corner.
pub fn card(ui: &mut Ui, images: &mut Images, t: Option<&Track>, title: &str, sub: &str, side: f32) -> egui::Response {
    card_art(ui, images, t.and_then(|t| t.art.as_deref()), t.map(|t| t.id).unwrap_or(1), title, sub, side, false)
}

#[allow(clippy::too_many_arguments)]
pub fn card_art(ui: &mut Ui, images: &mut Images, art: Option<&str>, seed: i64, title: &str, sub: &str, side: f32, round: bool) -> egui::Response {
    let (rect, resp) = ui.allocate_exact_size(Vec2::new(side + 8.0, side + 62.0), Sense::click());
    let h = ui.ctx().animate_bool_with_time_and_easing(resp.id.with("hov"), resp.hovered(), 0.22, egui::emath::easing::cubic_out);
    let crect = Rect::from_min_size(rect.min + Vec2::new(4.0, 2.0), Vec2::splat(side));
    let s = 1.0 + 0.035 * h;
    let shown = Rect::from_center_size(crect.center(), crect.size() * s);
    let radius = if round { (side / 2.0) as u8 } else { 16 };
    if h > 0.0 {
        let sh = egui::Shadow { offset: [0, 14], blur: 36, spread: 0, color: Color32::from_black_alpha((170.0 * h) as u8) };
        ui.painter().add(sh.as_shape(shown, CornerRadius::same(radius)));
    }
    paint_cover_seed(ui, images, art, seed, shown, radius, true);
    if h > 0.01 && !round {
        let a = accent(ui);
        let c = shown.right_bottom() - Vec2::splat(30.0) + Vec2::new(0.0, (1.0 - h) * 12.0);
        ui.painter().circle_filled(c, 22.0, a.gamma_multiply(h));
        play_glyph(ui.painter(), c + Vec2::new(1.0, 0.0), 15.0, 0.0, on_accent(a).gamma_multiply(h));
    }
    let tf = font(14.5, 600);
    let sf = font(13.0, 400);
    let p = ui.painter();
    let (x, align) = if round { (crect.center().x, egui::Align2::CENTER_CENTER) } else { (crect.left() + 2.0, egui::Align2::LEFT_CENTER) };
    p.text(egui::pos2(x, crect.bottom() + 20.0), align, elide(ui, title, &tf, side), tf, TEXT);
    p.text(egui::pos2(x, crect.bottom() + 40.0), align, elide(ui, sub, &sf, side), sf, DIM);
    resp.on_hover_cursor(egui::CursorIcon::PointingHand)
}

/// A row of the chart: a big outlined place number (the first one solid),
/// the cover, the title and the artist.
pub fn chart_row(ui: &mut Ui, images: &mut Images, t: &Track, rank: usize, width: f32, rc: &RowCtx) -> egui::Response {
    let (rect, resp) = ui.allocate_exact_size(Vec2::new(width, 76.0), Sense::click());
    let h = ui.ctx().animate_bool_with_time(resp.id.with("hov"), resp.hovered() || resp.context_menu_opened(), 0.14);
    let playing = rc.playing == Some(t.id);
    let p = ui.painter();
    if h > 0.0 || playing {
        p.rect_filled(rect, CornerRadius::same(16), Color32::from_white_alpha((if playing { 12.0f32.max(9.0 * h) } else { 9.0 * h }) as u8));
    }
    let num = rank.to_string();
    let nf = font(40.0, 800);
    let nx = rect.left() + 46.0;
    if rank == 1 {
        text(p, egui::pos2(nx, rect.center().y), egui::Align2::CENTER_CENTER, &num, nf, TEXT, -1.5);
    } else {
        outlined(p, egui::pos2(nx, rect.center().y), egui::Align2::CENTER_CENTER, &num, nf, Color32::from_gray(150), BG, 1.0);
    }
    let cov = Rect::from_min_size(egui::pos2(rect.left() + 86.0, rect.center().y - 28.0), Vec2::splat(56.0));
    paint_cover(ui, images, Some(t), cov, 12, false);
    let x = cov.right() + 14.0;
    let w = rect.right() - x - 16.0;
    let p = ui.painter();
    let tf = font(15.5, if playing { 700 } else { 600 });
    p.text(egui::pos2(x, rect.center().y - 10.0), egui::Align2::LEFT_CENTER, elide(ui, &t.title, &tf, w - 24.0), tf, TEXT);
    let af = font(13.0, 400);
    p.text(egui::pos2(x, rect.center().y + 11.0), egui::Align2::LEFT_CENTER, elide(ui, &t.artist, &af, w - 24.0), af, DIM);
    if playing {
        eq_bars(p, egui::pos2(rect.right() - 22.0, rect.center().y), 14.0, accent(ui), rc.time, rc.moving);
    }
    resp.on_hover_cursor(egui::CursorIcon::PointingHand)
}

pub fn section(ui: &mut Ui, title: &str) {
    ui.add_space(30.0);
    ui.label(job(title, font(23.0, 700), TEXT, -0.6));
    ui.add_space(12.0);
}

/// The phone's page title: Onest ExtraBold, tight.
pub fn page_title(ui: &mut Ui, title: &str, sub: Option<&str>) {
    ui.add_space(4.0);
    ui.label(job(title, font(40.0, 800), TEXT, -1.6));
    if let Some(s) = sub {
        ui.add_space(2.0);
        ui.label(RichText::new(s).font(font(14.5, 400)).color(DIM));
    }
    ui.add_space(16.0);
}

pub fn empty(ui: &mut Ui, icon: char, title: &str, sub: &str) {
    ui.add_space(70.0);
    ui.vertical_centered(|ui| {
        let (r, _) = ui.allocate_exact_size(Vec2::splat(92.0), Sense::hover());
        ui.painter().circle_filled(r.center(), 46.0, Color32::from_white_alpha(8));
        ui.painter().circle_stroke(r.center(), 46.0, Stroke::new(1.0, Color32::from_white_alpha(18)));
        ui.painter().text(r.center(), egui::Align2::CENTER_CENTER, icon.to_string(), icon_font(38.0, false), DIM);
        ui.add_space(16.0);
        ui.label(job(title, font(20.0, 700), TEXT, -0.4));
        ui.add_space(4.0);
        ui.label(RichText::new(sub).font(font(14.0, 400)).color(DIM));
    });
}

pub fn right_aligned(ui: &mut Ui, add: impl FnOnce(&mut Ui)) {
    ui.with_layout(Layout::right_to_left(Align::Center), add);
}

/// A rectangle fading from [top] to [bottom].
pub fn vgradient(p: &egui::Painter, rect: Rect, top: Color32, bottom: Color32) {
    let mut mesh = egui::Mesh::default();
    mesh.colored_vertex(rect.left_top(), top);
    mesh.colored_vertex(rect.right_top(), top);
    mesh.colored_vertex(rect.left_bottom(), bottom);
    mesh.colored_vertex(rect.right_bottom(), bottom);
    mesh.add_triangle(0, 1, 2);
    mesh.add_triangle(1, 2, 3);
    p.add(egui::Shape::mesh(mesh));
}

/// A soft round glow: [color] in the middle fading to nothing at [r].
pub fn radial(p: &egui::Painter, c: egui::Pos2, r: f32, color: Color32) {
    let mut mesh = egui::Mesh::default();
    mesh.colored_vertex(c, color);
    let n = 64;
    for k in 0..=n {
        let a = k as f32 / n as f32 * std::f32::consts::TAU;
        mesh.colored_vertex(c + Vec2::angled(a) * r, Color32::TRANSPARENT);
    }
    // A second ring at half the radius keeps the falloff soft, not a cone.
    let mid = color.gamma_multiply(0.42);
    let base = mesh.vertices.len() as u32;
    for k in 0..=n {
        let a = k as f32 / n as f32 * std::f32::consts::TAU;
        mesh.colored_vertex(c + Vec2::angled(a) * r * 0.45, mid);
    }
    for k in 0..n as u32 {
        // centre → mid ring
        mesh.add_triangle(0, base + k, base + k + 1);
        // mid ring → outer ring
        mesh.add_triangle(base + k, 1 + k, 1 + k + 1);
        mesh.add_triangle(base + k, base + k + 1, 1 + k + 1);
    }
    p.add(egui::Shape::mesh(mesh));
}

/// A popup of frosted glass over [resp] that rises and fades in.
pub fn glass_popup<R>(resp: &egui::Response, width: f32, add: impl FnOnce(&mut Ui) -> R) -> Option<R> {
    let id = egui::Popup::default_response_id(resp);
    let open = egui::Popup::is_id_open(&resp.ctx, id);
    let k = resp.ctx.animate_bool_with_time_and_easing(id.with("rise"), open, 0.26, egui::emath::easing::cubic_out);
    egui::Popup::from_toggle_button_response(resp)
        .close_behavior(egui::PopupCloseBehavior::CloseOnClickOutside)
        .align(egui::RectAlign::TOP)
        .gap(16.0)
        .frame(egui::Frame::NONE)
        .show(|ui| {
            appear(ui, Fx { a: k.max(0.001), dy: (1.0 - k) * 14.0 }, |ui| {
                egui::Frame::new()
                    .fill(Color32::from_rgba_premultiplied(16, 16, 19, 246))
                    .stroke(Stroke::new(1.0, Color32::from_white_alpha(22)))
                    .corner_radius(CornerRadius::same(24))
                    .shadow(egui::Shadow { offset: [0, 18], blur: 50, spread: 0, color: Color32::from_black_alpha(200) })
                    .inner_margin(egui::Margin::same(22))
                    .show(ui, |ui| {
                        ui.set_width(width);
                        add(ui)
                    })
                    .inner
            })
        })
        .map(|r| r.inner)
}

/// A popup's head: a bold title and a line under it.
pub fn popup_head(ui: &mut Ui, title: &str, sub: &str) {
    ui.label(job(title, font(22.0, 800), TEXT, -0.6));
    if !sub.is_empty() {
        ui.add_space(2.0);
        ui.label(RichText::new(sub).font(font(13.5, 400)).color(DIM));
    }
    ui.add_space(14.0);
}

/// Draws [add] faded in and moved by [offset].
pub fn slide<R>(ui: &mut Ui, a: f32, offset: Vec2, add: impl FnOnce(&mut Ui) -> R) -> R {
    if a >= 1.0 && offset == Vec2::ZERO {
        return add(ui);
    }
    ui.with_visual_transform(TSTransform::from_translation(offset), |ui| {
        ui.multiply_opacity(a.clamp(0.0, 1.0));
        add(ui)
    })
    .inner
}
