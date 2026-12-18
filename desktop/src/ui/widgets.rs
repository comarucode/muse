//! Pieces every page uses: icons, buttons, covers, the song table.

use std::collections::HashSet;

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
}

pub fn icon_text(c: char, size: f32, fill: bool) -> RichText {
    RichText::new(c.to_string()).font(FontId::new(size, FontFamily::Name(if fill { "ph-fill" } else { "ph" }.into())))
}

/// A round icon button without a box; brighter on hover.
pub fn icon_button(ui: &mut Ui, c: char, size: f32, on: bool, tip: &str) -> egui::Response {
    icon_button_fill(ui, c, size, on, false, tip)
}

pub fn icon_button_fill(ui: &mut Ui, c: char, size: f32, on: bool, fill: bool, tip: &str) -> egui::Response {
    let side = size + 14.0;
    let (rect, resp) = ui.allocate_exact_size(Vec2::splat(side), Sense::click());
    let color = if on {
        accent(ui)
    } else if resp.hovered() {
        TEXT
    } else {
        DIM
    };
    if resp.hovered() {
        ui.painter().circle_filled(rect.center(), side / 2.0, HOVER);
    }
    ui.painter().text(
        rect.center(),
        egui::Align2::CENTER_CENTER,
        c.to_string(),
        FontId::new(size, FontFamily::Name(if fill { "ph-fill" } else { "ph" }.into())),
        color,
    );
    let resp = resp.on_hover_cursor(egui::CursorIcon::PointingHand);
    if tip.is_empty() {
        resp
    } else {
        resp.on_hover_text(tip)
    }
}

/// The white pill button the app uses for main actions.
pub fn pill(ui: &mut Ui, icon: Option<char>, label: &str, primary: bool) -> egui::Response {
    let font = FontId::proportional(14.0);
    let galley = ui.painter().layout_no_wrap(label.to_string(), font.clone(), TEXT);
    let w = galley.size().x + if icon.is_some() { 52.0 } else { 32.0 };
    let (rect, resp) = ui.allocate_exact_size(Vec2::new(w, 38.0), Sense::click());
    let (bg, fg) = if primary {
        let a = accent(ui);
        (if resp.hovered() { a.gamma_multiply(0.88) } else { a }, on_accent(a))
    } else {
        (if resp.hovered() { HOVER2 } else { CARD }, TEXT)
    };
    ui.painter().rect_filled(rect, CornerRadius::same(19), bg);
    let mut x = rect.left() + 16.0;
    if let Some(c) = icon {
        ui.painter().text(egui::pos2(x + 9.0, rect.center().y), egui::Align2::CENTER_CENTER, c.to_string(), FontId::new(18.0, FontFamily::Name("ph-fill".into())), fg);
        x += 24.0;
    }
    ui.painter().text(egui::pos2(x, rect.center().y), egui::Align2::LEFT_CENTER, label, font, fg);
    resp.on_hover_cursor(egui::CursorIcon::PointingHand)
}

/// A drawn cover for songs without a picture: a soft gradient and a note.
pub fn placeholder(ui: &Ui, rect: Rect, seed: i64, radius: u8) {
    let hue = (seed.rem_euclid(360)) as f32 / 360.0;
    let a: Color32 = egui::ecolor::Hsva::new(hue, 0.35, 0.28, 1.0).into();
    let b: Color32 = egui::ecolor::Hsva::new((hue + 0.12) % 1.0, 0.45, 0.12, 1.0).into();
    let p = ui.painter();
    p.rect_filled(rect, CornerRadius::same(radius), b);
    let inner = rect.shrink(rect.width() * 0.18);
    p.circle_filled(inner.center(), inner.width() * 0.42, a);
    p.text(rect.center(), egui::Align2::CENTER_CENTER, ic::NOTE.to_string(), FontId::new(rect.width() * 0.32, FontFamily::Name("ph".into())), Color32::from_white_alpha(150));
}

pub fn cover(ui: &mut Ui, images: &mut Images, t: Option<&Track>, side: f32, radius: u8, big: bool) -> egui::Response {
    let (rect, resp) = ui.allocate_exact_size(Vec2::splat(side), Sense::click());
    paint_cover(ui, images, t, rect, radius, big);
    resp
}

pub fn paint_cover(ui: &Ui, images: &mut Images, t: Option<&Track>, rect: Rect, radius: u8, big: bool) {
    let art = t.and_then(|t| t.art.clone());
    let tex = art.as_deref().and_then(|u| images.get(u, if big { Size::Big } else { Size::Small }));
    match tex {
        Some(tex) => {
            egui::Image::new((tex.id(), rect.size())).corner_radius(CornerRadius::same(radius)).paint_at(ui, rect);
        }
        None => placeholder(ui, rect, t.map(|t| t.id).unwrap_or(7), radius),
    }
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
}

pub struct RowCtx<'a> {
    pub liked: &'a HashSet<i64>,
    pub playing: Option<i64>,
    pub playlists: &'a [(u64, String)],
    /// The playlist being shown, for «Убрать из плейлиста».
    pub in_playlist: Option<u64>,
    pub local: bool,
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

pub const ROW: f32 = 54.0;

/// The song table: number, cover, title and artist, album, source, heart,
/// length. Double click plays; right click opens the menu.
pub fn track_table(ui: &mut Ui, images: &mut Images, list: &[Track], rc: &RowCtx, id: &str, out: &mut Option<Act>) {
    let width = ui.available_width();
    let wide = width > 760.0;
    // Header.
    ui.horizontal(|ui| {
        ui.add_space(14.0);
        let (r, _) = ui.allocate_exact_size(Vec2::new(width - 28.0, 24.0), Sense::hover());
        let p = ui.painter();
        let f = FontId::proportional(12.0);
        p.text(egui::pos2(r.left() + 12.0, r.center().y), egui::Align2::CENTER_CENTER, "#", f.clone(), FAINT);
        p.text(egui::pos2(r.left() + 40.0, r.center().y), egui::Align2::LEFT_CENTER, "Название", f.clone(), FAINT);
        if wide {
            p.text(egui::pos2(r.left() + r.width() * 0.52, r.center().y), egui::Align2::LEFT_CENTER, "Альбом", f.clone(), FAINT);
            p.text(egui::pos2(r.left() + r.width() * 0.75, r.center().y), egui::Align2::LEFT_CENTER, "Источник", f.clone(), FAINT);
        }
        p.text(egui::pos2(r.right() - 8.0, r.center().y), egui::Align2::RIGHT_CENTER, "Время", f, FAINT);
    });
    ui.painter().hline(ui.min_rect().x_range().shrink(14.0), ui.cursor().top(), Stroke::new(1.0, LINE));
    ui.add_space(4.0);
    egui::ScrollArea::vertical().id_salt(id).auto_shrink([false, false]).show_rows(ui, ROW, list.len(), |ui, range| {
        for i in range {
            row(ui, images, list, i, rc, wide, out);
        }
        ui.add_space(12.0);
    });
}

fn row(ui: &mut Ui, images: &mut Images, list: &[Track], i: usize, rc: &RowCtx, wide: bool, out: &mut Option<Act>) {
    let t = &list[i];
    let w = ui.available_width();
    let (rect, resp) = ui.allocate_exact_size(Vec2::new(w, ROW), Sense::click());
    let rect = rect.shrink2(Vec2::new(14.0, 2.0));
    let playing = rc.playing == Some(t.id);
    let hovered = resp.hovered() || resp.context_menu_opened();
    let p = ui.painter();
    if hovered {
        p.rect_filled(rect, CornerRadius::same(8), HOVER);
    }
    let dim = if t.locked { FAINT } else { DIM };
    let main = if t.locked { FAINT } else if playing { accent(ui) } else { TEXT };
    let cy = rect.center().y;
    // Number, or play on hover.
    let num = Rect::from_center_size(egui::pos2(rect.left() + 12.0, cy), Vec2::splat(24.0));
    if hovered && !t.locked {
        p.text(num.center(), egui::Align2::CENTER_CENTER, ic::PLAY.to_string(), FontId::new(16.0, FontFamily::Name("ph-fill".into())), TEXT);
    } else if playing {
        p.text(num.center(), egui::Align2::CENTER_CENTER, ic::WAVE.to_string(), FontId::new(16.0, FontFamily::Name("ph".into())), accent(ui));
    } else {
        p.text(num.center(), egui::Align2::CENTER_CENTER, (i + 1).to_string(), FontId::proportional(13.0), FAINT);
    }
    let cov = Rect::from_min_size(egui::pos2(rect.left() + 32.0, cy - 20.0), Vec2::splat(40.0));
    paint_cover(ui, images, Some(t), cov, 6, false);
    let p = ui.painter();
    let title_x = cov.right() + 12.0;
    let right_edge = rect.right() - 8.0;
    let title_w = if wide { rect.width() * 0.52 - (title_x - rect.left()) - 16.0 } else { right_edge - title_x - 110.0 };
    let tf = FontId::proportional(14.5);
    let af = FontId::proportional(12.5);
    p.text(egui::pos2(title_x, cy - 9.0), egui::Align2::LEFT_CENTER, elide(ui, &t.title, &tf, title_w), tf, main);
    let mut artist = t.artist.clone();
    if t.locked {
        artist = format!("{artist} · недоступен");
    }
    p.text(egui::pos2(title_x, cy + 10.0), egui::Align2::LEFT_CENTER, elide(ui, &artist, &af, title_w), af.clone(), dim);
    if wide {
        let ax = rect.left() + rect.width() * 0.52;
        let album = t.release_name.clone().unwrap_or_default();
        p.text(egui::pos2(ax, cy), egui::Align2::LEFT_CENTER, elide(ui, &album, &af, rect.width() * 0.21), af.clone(), dim);
        let sx = rect.left() + rect.width() * 0.75;
        let src = match (&t.format, t.source()) {
            (Some(f), s) if !s.is_empty() => format!("{s} · {}", f.split(" · ").next().unwrap_or(f)),
            (_, s) => s.to_string(),
        };
        p.text(egui::pos2(sx, cy), egui::Align2::LEFT_CENTER, elide(ui, &src, &af, rect.width() * 0.13), af.clone(), FAINT);
    }
    p.text(egui::pos2(right_edge, cy), egui::Align2::RIGHT_CENTER, if t.seconds > 0 { t.length() } else { "—".into() }, FontId::proportional(13.0), dim);
    // Heart.
    let liked = rc.liked.contains(&t.id);
    let heart = Rect::from_center_size(egui::pos2(right_edge - 62.0, cy), Vec2::splat(26.0));
    if (hovered || liked) && !t.locked {
        let hr = ui.interact(heart, ui.id().with(("heart", t.id, i)), Sense::click());
        let col = if liked { accent(ui) } else if hr.hovered() { TEXT } else { DIM };
        ui.painter().text(heart.center(), egui::Align2::CENTER_CENTER, ic::HEART.to_string(), FontId::new(17.0, FontFamily::Name(if liked { "ph-fill" } else { "ph" }.into())), col);
        if hr.clicked() {
            *out = Some(Act::Like(t.clone()));
            return;
        }
    }
    if !t.locked {
        let num_hit = ui.interact(num.expand(6.0), ui.id().with(("num", t.id, i)), Sense::click());
        if num_hit.clicked() || resp.double_clicked() {
            *out = Some(Act::Play(list.to_vec(), i));
        }
        resp.context_menu(|ui| track_menu(ui, list, i, rc, out));
    }
}

/// A square card with a cover and two lines, for shelves on the home page.
pub fn card(ui: &mut Ui, images: &mut Images, t: Option<&Track>, title: &str, sub: &str, side: f32) -> egui::Response {
    let (rect, resp) = ui.allocate_exact_size(Vec2::new(side + 20.0, side + 72.0), Sense::click());
    let p = ui.painter();
    if resp.hovered() {
        p.rect_filled(rect, CornerRadius::same(12), HOVER);
    }
    let crect = Rect::from_min_size(rect.min + Vec2::splat(10.0), Vec2::splat(side));
    paint_cover(ui, images, t, crect, 10, true);
    if resp.hovered() {
        let c = crect.right_bottom() - Vec2::splat(26.0);
        let a = accent(ui);
        ui.painter().circle_filled(c, 20.0, a);
        ui.painter().text(c + Vec2::new(1.0, 0.0), egui::Align2::CENTER_CENTER, ic::PLAY.to_string(), FontId::new(18.0, FontFamily::Name("ph-fill".into())), on_accent(a));
    }
    let tf = FontId::proportional(14.0);
    let sf = FontId::proportional(12.5);
    let p = ui.painter();
    p.text(egui::pos2(crect.left(), crect.bottom() + 16.0), egui::Align2::LEFT_CENTER, elide(ui, title, &tf, side), tf, TEXT);
    p.text(egui::pos2(crect.left(), crect.bottom() + 36.0), egui::Align2::LEFT_CENTER, elide(ui, sub, &sf, side), sf, DIM);
    resp.on_hover_cursor(egui::CursorIcon::PointingHand)
}

pub fn section(ui: &mut Ui, title: &str) {
    ui.add_space(18.0);
    ui.label(RichText::new(title).size(20.0).strong().color(TEXT));
    ui.add_space(6.0);
}

pub fn page_title(ui: &mut Ui, title: &str, sub: Option<&str>) {
    ui.add_space(6.0);
    ui.label(RichText::new(title).size(30.0).strong().color(TEXT));
    if let Some(s) = sub {
        ui.label(RichText::new(s).size(13.5).color(DIM));
    }
    ui.add_space(10.0);
}

pub fn empty(ui: &mut Ui, icon: char, title: &str, sub: &str) {
    ui.add_space(60.0);
    ui.vertical_centered(|ui| {
        ui.label(icon_text(icon, 46.0, false).color(FAINT));
        ui.add_space(8.0);
        ui.label(RichText::new(title).size(18.0).color(TEXT));
        ui.add_space(2.0);
        ui.label(RichText::new(sub).size(13.5).color(DIM));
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
