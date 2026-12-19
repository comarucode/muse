//! The player along the bottom and the panel on the right.

use std::time::{Duration, Instant};

use egui::{Color32, CornerRadius, FontFamily, FontId, Frame, Margin, Rect, RichText, Sense, Stroke, Ui, Vec2};

use super::theme::*;
use super::widgets::{self, ic, Act};
use super::{App, Page, Panel};
use crate::audio::eq::{Tone, HZ, RANGE};
use crate::model::time;
use crate::player::{Repeat, Sleep, State};

/// The mini player: a card of frosted glass floating over the bottom of the
/// window. It sinks away on the big player, which has its own controls.
pub fn player_bar(app: &mut App, ui: &mut Ui) {
    let hide = ui.ctx().animate_bool_with_time_and_easing(egui::Id::new("bar-hide"), app.page == Page::Playing, 0.35, egui::emath::easing::cubic_in_out);
    if hide >= 0.999 {
        return;
    }
    let h = 104.0 * (1.0 - hide);
    egui::Panel::bottom("bar")
        .exact_size(h)
        .resizable(false)
        .show_separator_line(false)
        .frame(Frame::new().fill(BG).inner_margin(Margin { left: 14, right: 14, top: 4, bottom: 12 }))
        .show(ui, |ui| {
            let outer = ui.available_rect_before_wrap();
            let card = Rect::from_min_size(outer.min, Vec2::new(outer.width(), 88.0));
            ui.set_clip_rect(ui.clip_rect().intersect(outer.expand2(Vec2::new(14.0, 4.0))));
            ui.multiply_opacity(1.0 - hide);
            widgets::glass(ui.painter(), card, 22, true);
            if app.player.current().is_some() {
                // A faint glow of the cover inside the card.
                let p = ui.painter().with_clip_rect(card.shrink(1.0).intersect(ui.clip_rect()));
                widgets::radial(&p, card.left_center() + Vec2::new(60.0, 0.0), 260.0, app.glow().gamma_multiply(0.35));
            }
            let full = card.shrink2(Vec2::new(14.0, 10.0));
            let third = full.width() / 3.6;
            let left = Rect::from_min_size(full.min, Vec2::new(third, full.height()));
            let right = Rect::from_min_max(egui::pos2(full.right() - third, full.top()), full.max);
            let mid = Rect::from_min_max(egui::pos2(left.right() + 16.0, full.top()), egui::pos2(right.left() - 16.0, full.bottom()));
            now(app, &mut ui.new_child(egui::UiBuilder::new().max_rect(left)));
            controls(app, &mut ui.new_child(egui::UiBuilder::new().max_rect(mid)));
            extras(app, &mut ui.new_child(egui::UiBuilder::new().max_rect(right).layout(egui::Layout::right_to_left(egui::Align::Center))));
        });
}

fn now(app: &mut App, ui: &mut Ui) {
    let Some(t) = app.player.current().cloned() else {
        ui.horizontal_centered(|ui| {
            let (r, _) = ui.allocate_exact_size(Vec2::splat(62.0), Sense::hover());
            widgets::paint_cover_seed(ui, &mut app.images, None, 4, r, 14, false);
            ui.add_space(6.0);
            ui.vertical(|ui| {
                ui.add_space(14.0);
                ui.label(RichText::new("Тишина").font(font(15.0, 600)).color(TEXT));
                ui.label(RichText::new("Включи волну или найди песню").font(font(13.0, 400)).color(DIM));
            });
        });
        return;
    };
    ui.horizontal_centered(|ui| {
        let r = widgets::cover(ui, &mut app.images, Some(&t), 62.0, 14, false).on_hover_text("Открыть плеер");
        if r.clicked() {
            if app.page == Page::Playing {
                app.go_back();
            } else {
                app.go(Page::Playing);
            }
        }
        ui.add_space(6.0);
        let w = (ui.available_width() - 50.0).max(60.0);
        ui.vertical(|ui| {
            ui.add_space(14.0);
            let tf = font(15.0, 600);
            ui.add(egui::Label::new(RichText::new(widgets::elide(ui, &t.title, &tf, w)).font(tf).color(TEXT)).selectable(false));
            let af = font(13.0, 400);
            let r = ui.add(egui::Label::new(RichText::new(widgets::elide(ui, &t.artist, &af, w)).font(af).color(DIM)).sense(Sense::click()).selectable(false));
            if let Some((name, key)) = t.credits.iter().next() {
                let r = r.on_hover_cursor(egui::CursorIcon::PointingHand);
                if r.clicked() {
                    app.act(Act::Artist(name.clone(), key.clone()));
                }
            }
        });
        let liked = app.lib.is_liked(&t);
        if widgets::icon_button_fill(ui, ic::HEART, 18.0, liked, liked, "В любимое (Ctrl+L)").clicked() {
            app.act(Act::Like(t.clone()));
        }
    });
}

fn controls(app: &mut App, ui: &mut Ui) {
    let rect = ui.max_rect();
    let cx = rect.center().x;
    let top = rect.top() + 20.0;
    let p = &mut app.player;
    let a = accent(ui);
    // Buttons.
    let btn = |ui: &mut Ui, x: f32, c: char, size: f32, on: bool, tip: &str| -> bool {
        let r = Rect::from_center_size(egui::pos2(x, top), Vec2::splat(size + 14.0));
        let resp = ui.interact(r, ui.id().with(("ctl", c as u32)), Sense::click()).on_hover_text(tip);
        let col = if on { a } else if resp.hovered() { TEXT } else { DIM };
        ui.painter().text(r.center(), egui::Align2::CENTER_CENTER, c.to_string(), FontId::new(size, FontFamily::Name(if on || c == ic::PREV || c == ic::NEXT { "ph-fill" } else { "ph" }.into())), col);
        if on {
            ui.painter().circle_filled(r.center() + Vec2::new(0.0, size * 0.75), 2.0, a);
        }
        resp.clicked()
    };
    if btn(ui, cx - 96.0, ic::SHUFFLE, 18.0, p.shuffle, "Вперемешку (Ctrl+S)") {
        let on = !p.shuffle;
        p.set_shuffle(on);
    }
    if btn(ui, cx - 50.0, ic::PREV, 20.0, false, "Предыдущая (Ctrl+←)") {
        p.previous();
    }
    if btn(ui, cx + 50.0, ic::NEXT, 20.0, false, "Следующая (Ctrl+→)") {
        p.next();
    }
    let (rc, rtip) = match p.repeat {
        Repeat::Off => (ic::REPEAT, "Повтор выключен (Ctrl+R)"),
        Repeat::All => (ic::REPEAT, "Повтор очереди (Ctrl+R)"),
        Repeat::One => (ic::REPEAT_ONE, "Повтор песни (Ctrl+R)"),
    };
    if btn(ui, cx + 96.0, rc, 18.0, p.repeat != Repeat::Off, rtip) {
        p.cycle_repeat();
    }
    // Play.
    let busy = matches!(p.state, State::Finding | State::Loading) || (p.engine.buffering() && p.playing());
    let resp = widgets::round_play(ui, "bar", egui::pos2(cx, top), 42.0, p.playing(), busy).on_hover_text("Пауза (Пробел)");
    if resp.clicked() {
        p.toggle();
    }
    // Progress.
    let len = p.length();
    let pos = p.position().min(if len > 0.0 { len } else { f64::MAX });
    let y = rect.top() + 51.0;
    let bar = Rect::from_min_max(egui::pos2(rect.left() + 48.0, y - 8.0), egui::pos2(rect.right() - 48.0, y + 8.0));
    let f = FontId::proportional(11.5);
    ui.painter().text(egui::pos2(bar.left() - 10.0, y), egui::Align2::RIGHT_CENTER, time(pos), f.clone(), DIM);
    ui.painter().text(egui::pos2(bar.right() + 10.0, y), egui::Align2::LEFT_CENTER, if len > 0.0 { time(len) } else { "—".into() }, f, DIM);
    let bresp = ui.interact(bar, ui.id().with("seek"), Sense::click_and_drag());
    let frac_of = |x: f32| ((x - bar.left()) / bar.width()).clamp(0.0, 1.0);
    let dragging: Option<f32> = bresp.interact_pointer_pos().filter(|_| bresp.dragged() || bresp.is_pointer_button_down_on()).map(|pp| frac_of(pp.x));
    let shown = match dragging {
        Some(fr) => fr,
        None if len > 0.0 => (pos / len) as f32,
        None => 0.0,
    };
    let line = Rect::from_min_max(egui::pos2(bar.left(), y - 2.0), egui::pos2(bar.right(), y + 2.0));
    ui.painter().rect_filled(line, CornerRadius::same(2), Color32::from_gray(48));
    let filled = Rect::from_min_max(line.min, egui::pos2(line.left() + line.width() * shown, line.bottom()));
    let hot = bresp.hovered() || dragging.is_some();
    ui.painter().rect_filled(filled, CornerRadius::same(2), if hot { a } else { TEXT });
    if hot {
        ui.painter().circle_filled(egui::pos2(filled.right(), y), 6.0, TEXT);
        if let Some(hp) = bresp.hover_pos() {
            if len > 0.0 {
                let t = frac_of(hp.x) as f64 * len;
                bresp.clone().on_hover_text_at_pointer(time(t));
            }
        }
    }
    if (bresp.drag_stopped() || bresp.clicked()) && len > 0.0 {
        if let Some(pp) = bresp.interact_pointer_pos() {
            p.seek(frac_of(pp.x) as f64 * len);
        }
    }
    // A line about the state: which service, buffering, a failure.
    let note = match &p.state {
        State::Failed(e) => Some((format!("Не играет: {e}"), BAD)),
        State::Finding => Some((format!("Ищу звук · {}", p.provider), FAINT)),
        State::Loading => Some((format!("Загружаю · {}", p.provider), FAINT)),
        _ => None,
    };
    if let Some((text, col)) = note {
        let ff = FontId::proportional(11.0);
        let w = rect.width() - 120.0;
        let r = Rect::from_center_size(egui::pos2(cx, y + 13.0), Vec2::new(w, 13.0));
        ui.painter().text(r.center(), egui::Align2::CENTER_CENTER, widgets::elide(ui, &text, &ff, w), ff, col);
        if matches!(p.state, State::Failed(_)) {
            let rr = ui.interact(r, ui.id().with("retry"), Sense::click()).on_hover_text("Нажми, чтобы попробовать ещё раз");
            if rr.clicked() {
                p.retry();
            }
        }
    }
}

fn extras(app: &mut App, ui: &mut Ui) {
    ui.add_space(4.0);
    // Volume (right to left).
    let vol_w = 110.0;
    let (r, resp) = ui.allocate_exact_size(Vec2::new(vol_w, 30.0), Sense::click_and_drag());
    let y = r.center().y;
    let hot = ui.ctx().animate_bool_with_time(resp.id.with("hot"), resp.hovered() || resp.dragged(), 0.15);
    let th = 4.0 + 2.0 * hot;
    let line = Rect::from_center_size(r.center(), Vec2::new(r.width(), th));
    let v = if app.settings.muted { 0.0 } else { app.settings.volume };
    ui.painter().rect_filled(line, CornerRadius::same(3), Color32::from_white_alpha(40));
    ui.painter().rect_filled(Rect::from_min_max(line.min, egui::pos2(line.left() + line.width() * v, line.bottom())), CornerRadius::same(3), TEXT);
    ui.painter().circle_filled(egui::pos2(line.left() + line.width() * v, y), 6.0 * hot, TEXT);
    if let Some(pp) = resp.interact_pointer_pos() {
        if resp.dragged() || resp.clicked() {
            app.settings.volume = ((pp.x - line.left()) / line.width()).clamp(0.0, 1.0);
            app.settings.muted = false;
        }
    }
    if resp.hovered() {
        let d = ui.input(|i| i.smooth_scroll_delta.y);
        if d.abs() > 0.1 {
            app.settings.volume = (app.settings.volume + d / 600.0).clamp(0.0, 1.0);
            app.settings.muted = false;
        }
    }
    let resp = resp.on_hover_cursor(egui::CursorIcon::PointingHand);
    let _ = resp;
    let vi = if v <= 0.001 { ic::VOL_OFF } else if v < 0.45 { ic::VOL_LOW } else { ic::VOL_HIGH };
    if widgets::icon_button(ui, vi, 18.0, false, &format!("Громкость {}%", (v * 100.0).round())).clicked() {
        app.settings.muted = !app.settings.muted;
    }
    ui.add_space(4.0);
    // Output.
    let out = widgets::icon_button(ui, ic::SPEAKER, 18.0, app.settings.device.is_some(), "Куда выводить звук");
    if out.clicked() {
        app.devices = crate::audio::engine::devices();
    }
    widgets::glass_popup(&out, 340.0, |ui| output_menu(app, ui));
    // Equalizer.
    let eq = widgets::icon_button(ui, ic::EQ, 18.0, app.settings.tone != Tone::Flat, "Эквалайзер");
    widgets::glass_popup(&eq, 480.0, |ui| equalizer(app, ui));
    // Lyrics and queue.
    if widgets::icon_button(ui, ic::QUEUE, 18.0, app.settings.panel == Panel::Queue, "Очередь (Ctrl+Q)").clicked() {
        app.settings.panel = if app.settings.panel == Panel::Queue { Panel::None } else { Panel::Queue };
    }
    if widgets::icon_button(ui, ic::LYRICS, 18.0, app.settings.panel == Panel::Lyrics, "Текст песни (Ctrl+T)").clicked() {
        app.settings.panel = if app.settings.panel == Panel::Lyrics { Panel::None } else { Panel::Lyrics };
    }
    // Sleep timer.
    let sleeping = app.player.sleep != Sleep::Off;
    let more = widgets::icon_button(ui, ic::TIMER, 18.0, sleeping, &sleep_tip(app));
    widgets::glass_popup(&more, 330.0, |ui| sleep_menu(app, ui));
}

pub fn sleep_tip(app: &App) -> String {
    match app.player.sleep_left() {
        Some(d) => format!("Таймер сна: ещё {} мин", d.as_secs().div_ceil(60)),
        None if app.player.sleep == Sleep::EndOfSong => "Таймер сна: до конца песни".into(),
        None => "Таймер сна".into(),
    }
}

/// Where the sound goes: the system's choice first, then every device, the
/// chosen one ticked.
pub fn output_menu(app: &mut App, ui: &mut Ui) {
    ui.horizontal(|ui| {
        ui.vertical(|ui| {
            let now = app.player.engine.shared.device_name.lock().unwrap().clone();
            widgets::popup_head(ui, "Куда выводить звук", &if now.is_empty() { "Переключается на лету, без паузы".to_string() } else { format!("Сейчас: {now}") });
        });
        widgets::right_aligned(ui, |ui| {
            if widgets::icon_button(ui, ic::REFRESH, 16.0, false, "Обновить список").clicked() {
                app.devices = crate::audio::engine::devices();
            }
        });
    });
    let mut pick: Option<Option<String>> = None;
    let mut list: Vec<Option<String>> = vec![None];
    list.extend(app.devices.iter().cloned().map(Some));
    let since = ui.ctx().animate_bool_with_time(ui.id().with("out-open"), true, 0.0);
    let _ = since;
    for (i, d) in list.iter().enumerate() {
        let on = app.settings.device == *d;
        let (rect, resp) = ui.allocate_exact_size(Vec2::new(ui.available_width(), 50.0), Sense::click());
        let h = ui.ctx().animate_bool_with_time(resp.id.with("h"), resp.hovered(), 0.14);
        let k = ui.ctx().animate_bool_with_time(resp.id.with("on"), on, 0.2);
        let p = ui.painter();
        p.rect_filled(rect, CornerRadius::same(14), Color32::from_white_alpha((7.0 * h + 12.0 * k) as u8));
        let name = d.clone().unwrap_or_else(|| "Как в системе".into());
        let lower = name.to_lowercase();
        let icon = if d.is_none() { ic::GEAR } else if ["head", "науш", "airpods", "buds", "bluetooth"].iter().any(|w| lower.contains(w)) { ic::HEADPHONES } else { ic::SPEAKER };
        let ic_c = egui::pos2(rect.left() + 26.0, rect.center().y);
        p.circle_filled(ic_c, 16.0, Color32::from_white_alpha(10 + (20.0 * k) as u8));
        p.text(ic_c, egui::Align2::CENTER_CENTER, icon.to_string(), widgets::icon_font(17.0, on), widgets::lerp_color(DIM, TEXT, k.max(h)));
        let w = rect.width() - 100.0;
        p.text(egui::pos2(rect.left() + 52.0, rect.center().y), egui::Align2::LEFT_CENTER, widgets::elide(ui, &name, &font(14.5, if on { 600 } else { 500 }), w), font(14.5, if on { 600 } else { 500 }), widgets::lerp_color(DIM, TEXT, k.max(h)));
        if k > 0.01 {
            let c = egui::pos2(rect.right() - 22.0, rect.center().y);
            p.circle_filled(c, 10.0 * k, accent_color());
            let s = 4.5 * k;
            p.add(egui::Shape::line(vec![c + Vec2::new(-s, 0.0), c + Vec2::new(-s * 0.3, s * 0.7), c + Vec2::new(s, -s * 0.6)], Stroke::new(2.0, on_accent(accent_color()))));
        }
        if resp.on_hover_cursor(egui::CursorIcon::PointingHand).clicked() && !on {
            pick = Some(d.clone());
        }
        let _ = i;
    }
    if let Some(e) = app.player.engine.shared.device_error.lock().unwrap().clone() {
        ui.add_space(6.0);
        ui.label(RichText::new(e).font(font(12.5, 400)).color(BAD));
    }
    if let Some(d) = pick {
        app.settings.device = d.clone();
        app.player.engine.set_device(d);
    }
}

/// The sleep timer: what is left on a ring, and tiles to set it.
pub fn sleep_menu(app: &mut App, ui: &mut Ui) {
    let left = app.player.sleep_left();
    let sub = match (&app.player.sleep, left) {
        (Sleep::At(_), Some(d)) => format!("Muse остановится через {} мин", d.as_secs().div_ceil(60)),
        (Sleep::EndOfSong, _) => "Остановится, когда закончится песня".into(),
        _ => "Музыка затихнет и встанет на паузу".into(),
    };
    widgets::popup_head(ui, "Таймер сна", &sub);
    let active = app.player.sleep != Sleep::Off;
    let k = ui.ctx().animate_bool_with_time_and_easing(egui::Id::new("sleep-ring"), active, 0.35, egui::emath::easing::cubic_out);
    if k > 0.01 {
        // The ring: what is left of the time, or of the song.
        let (rect, _) = ui.allocate_exact_size(Vec2::new(ui.available_width(), 150.0 * k), Sense::hover());
        let c = rect.center();
        let r = 58.0 * k;
        let frac = match (&app.player.sleep, left, app.sleep_total) {
            (Sleep::At(_), Some(d), Some(t)) => (d.as_secs_f32() / t.as_secs_f32().max(1.0)).clamp(0.0, 1.0),
            (Sleep::EndOfSong, _, _) => {
                let len = app.player.length();
                if len > 0.0 { (1.0 - app.player.position() / len).clamp(0.0, 1.0) as f32 } else { 1.0 }
            }
            _ => 1.0,
        };
        let p = ui.painter();
        p.circle_stroke(c, r, Stroke::new(6.0, Color32::from_white_alpha(22)));
        let n = 90;
        let pts: Vec<egui::Pos2> = (0..=n).map(|j| c + Vec2::angled(-std::f32::consts::FRAC_PI_2 + j as f32 / n as f32 * frac * std::f32::consts::TAU) * r).collect();
        p.add(egui::Shape::line(pts, Stroke::new(6.0, accent_color().gamma_multiply(k))));
        let end = c + Vec2::angled(-std::f32::consts::FRAC_PI_2 + frac * std::f32::consts::TAU) * r;
        p.circle_filled(end, 6.0 * k, TEXT);
        let (big, small) = match (&app.player.sleep, left) {
            (Sleep::At(_), Some(d)) => {
                let s = d.as_secs();
                (if s >= 60 { s.div_ceil(60).to_string() } else { format!("0:{s:02}") }, if s >= 60 { "мин" } else { "сек" })
            }
            _ => ("♪".to_string(), "до конца песни"),
        };
        widgets::text(p, c - Vec2::new(0.0, 8.0), egui::Align2::CENTER_CENTER, &big, font(34.0 * k, 800), TEXT.gamma_multiply(k), -1.2);
        p.text(c + Vec2::new(0.0, 20.0), egui::Align2::CENTER_CENTER, small, font(12.0, 500), DIM.gamma_multiply(k));
        ui.ctx().request_repaint_after(Duration::from_millis(500));
        ui.add_space(10.0 * k);
    }
    // Tiles.
    let choices: [(Option<u64>, &str, &str); 6] = [(Some(15), "15", "мин"), (Some(30), "30", "мин"), (Some(45), "45", "мин"), (Some(60), "1", "час"), (Some(90), "1,5", "часа"), (None, "♪", "конец песни")];
    let gap = 8.0;
    let tw = (ui.available_width() - gap * 2.0) / 3.0;
    for row in choices.chunks(3) {
        ui.horizontal(|ui| {
            ui.spacing_mut().item_spacing.x = gap;
            for (mins, big, small) in row {
                let on = match (mins, &app.player.sleep) {
                    (None, Sleep::EndOfSong) => true,
                    (Some(m), Sleep::At(_)) => app.sleep_total == Some(Duration::from_secs(m * 60)),
                    _ => false,
                };
                let (rect, resp) = ui.allocate_exact_size(Vec2::new(tw, 64.0), Sense::click());
                let h = ui.ctx().animate_bool_with_time(resp.id.with("h"), resp.hovered(), 0.14);
                let kk = ui.ctx().animate_bool_with_time(resp.id.with("on"), on, 0.22);
                let s = widgets::press_scale(ui, &resp, 1.03, 0.94);
                let shown = Rect::from_center_size(rect.center(), rect.size() * s);
                let a = accent_color();
                let p = ui.painter();
                p.rect_filled(shown, CornerRadius::same(16), widgets::lerp_color(Color32::from_white_alpha((10.0 + 8.0 * h) as u8), a, kk));
                let fg = widgets::lerp_color(TEXT, on_accent(a), kk);
                widgets::text(p, shown.center() - Vec2::new(0.0, 8.0), egui::Align2::CENTER_CENTER, big, font(22.0, 800), fg, -0.8);
                p.text(shown.center() + Vec2::new(0.0, 14.0), egui::Align2::CENTER_CENTER, *small, font(11.5, 500), widgets::lerp_color(DIM, on_accent(a), kk));
                if resp.on_hover_cursor(egui::CursorIcon::PointingHand).clicked() {
                    match mins {
                        Some(m) => {
                            let d = Duration::from_secs(m * 60);
                            app.player.sleep = Sleep::At(Instant::now() + d);
                            app.sleep_total = Some(d);
                            app.toast(format!("Muse остановится через {}", if *m >= 60 { format!("{big} {small}") } else { format!("{m} минут") }));
                        }
                        None => {
                            app.player.sleep = Sleep::EndOfSong;
                            app.sleep_total = None;
                            app.toast("Muse остановится в конце песни");
                        }
                    }
                }
            }
        });
        ui.add_space(gap);
    }
    if active {
        ui.add_space(4.0);
        ui.vertical_centered(|ui| {
            if widgets::pill(ui, Some(ic::X), "Выключить таймер", false).clicked() {
                app.player.sleep = Sleep::Off;
                app.sleep_total = None;
                app.toast("Таймер сна выключен");
            }
        });
    }
}

/// The equalizer as a curve: five points to drag up and down, the sound's
/// shape drawn smooth between them, presets above.
pub fn equalizer(app: &mut App, ui: &mut Ui) {
    let name = app.settings.tone.label();
    widgets::popup_head(ui, "Эквалайзер", &format!("{name} · работает со всеми сервисами"));
    ui.horizontal_wrapped(|ui| {
        ui.spacing_mut().item_spacing = Vec2::new(6.0, 6.0);
        for t in Tone::ALL {
            if t == Tone::Custom && app.settings.custom == [0.0; 5] && app.settings.tone != Tone::Custom {
                continue;
            }
            if widgets::chip(ui, t.label(), app.settings.tone == t).clicked() {
                app.settings.tone = t;
                app.player.engine.set_eq(t.bands(&app.settings.custom));
            }
        }
    });
    ui.add_space(16.0);
    let target = app.settings.tone.bands(&app.settings.custom);
    let (rect, _) = ui.allocate_exact_size(Vec2::new(ui.available_width(), 230.0), Sense::hover());
    let plot = Rect::from_min_max(rect.min + Vec2::new(0.0, 14.0), rect.max - Vec2::new(0.0, 34.0));
    let p = ui.painter();
    p.rect_filled(rect, CornerRadius::same(18), Color32::from_white_alpha(5));
    let y_of = |g: f32| plot.center().y - g / RANGE * plot.height() / 2.0;
    for g in [-12.0, -6.0, 0.0, 6.0, 12.0] {
        let y = y_of(g);
        let col = if g == 0.0 { Color32::from_white_alpha(40) } else { Color32::from_white_alpha(12) };
        p.line_segment([egui::pos2(plot.left() + 34.0, y), egui::pos2(plot.right() - 12.0, y)], Stroke::new(1.0, col));
        p.text(egui::pos2(plot.left() + 12.0, y), egui::Align2::LEFT_CENTER, if g > 0.0 { format!("+{g}") } else { format!("{g}") }, font(10.5, 500), FAINT);
    }
    let xs: Vec<f32> = (0..5).map(|i| plot.left() + 70.0 + i as f32 * (plot.width() - 110.0) / 4.0).collect();
    // The points ease to where they are going, so presets glide.
    let mut shown = [0.0f32; 5];
    for i in 0..5 {
        shown[i] = ui.ctx().animate_value_with_time(egui::Id::new(("eq-band", i)), target[i], 0.25);
    }
    // A smooth curve through the points (Catmull-Rom), flat past the ends.
    let pts: Vec<egui::Pos2> = {
        let mut ctrl = vec![egui::pos2(plot.left() + 34.0, y_of(shown[0]))];
        ctrl.extend((0..5).map(|i| egui::pos2(xs[i], y_of(shown[i]))));
        ctrl.push(egui::pos2(plot.right() - 12.0, y_of(shown[4])));
        let mut out = vec![];
        for s in 0..ctrl.len() - 1 {
            let p0 = ctrl[s.saturating_sub(1)];
            let p1 = ctrl[s];
            let p2 = ctrl[s + 1];
            let p3 = ctrl[(s + 2).min(ctrl.len() - 1)];
            for j in 0..16 {
                let t = j as f32 / 16.0;
                let t2 = t * t;
                let t3 = t2 * t;
                let f = |a: f32, b: f32, c: f32, d: f32| 0.5 * (2.0 * b + (-a + c) * t + (2.0 * a - 5.0 * b + 4.0 * c - d) * t2 + (-a + 3.0 * b - 3.0 * c + d) * t3);
                out.push(egui::pos2(f(p0.x, p1.x, p2.x, p3.x), f(p0.y, p1.y, p2.y, p3.y)));
            }
        }
        out.push(*ctrl.last().unwrap());
        out
    };
    let a = accent_color();
    let zero = y_of(0.0);
    let mut mesh = egui::Mesh::default();
    for q in &pts {
        let strength = ((zero - q.y).abs() / (plot.height() / 2.0)).clamp(0.0, 1.0);
        mesh.colored_vertex(*q, a.gamma_multiply(0.12 + 0.3 * strength));
        mesh.colored_vertex(egui::pos2(q.x, zero), a.gamma_multiply(0.02));
    }
    for k in 0..pts.len() as u32 - 1 {
        let i = k * 2;
        mesh.add_triangle(i, i + 1, i + 2);
        mesh.add_triangle(i + 1, i + 2, i + 3);
    }
    p.add(egui::Shape::mesh(mesh));
    p.add(egui::Shape::line(pts, Stroke::new(2.5, a)));
    // The handles.
    let mut bands = target;
    let mut changed = false;
    for i in 0..5 {
        let c = egui::pos2(xs[i], y_of(shown[i]));
        let hit = Rect::from_center_size(egui::pos2(xs[i], plot.center().y), Vec2::new(54.0, plot.height() + 24.0));
        let r = ui.interact(hit, ui.id().with(("eq-knob", i)), Sense::click_and_drag()).on_hover_cursor(egui::CursorIcon::ResizeVertical);
        if r.dragged() || r.drag_started() {
            if let Some(pp) = r.interact_pointer_pos() {
                let g = ((plot.center().y - pp.y) / (plot.height() / 2.0) * RANGE).clamp(-RANGE, RANGE);
                let g = (g * 2.0).round() / 2.0;
                if g != bands[i] {
                    bands[i] = g;
                    changed = true;
                }
            }
        }
        if r.hovered() {
            let d: f32 = ui.input(|inp| inp.events.iter().map(|e| if let egui::Event::MouseWheel { delta, .. } = e { delta.y } else { 0.0 }).sum());
            if d != 0.0 {
                bands[i] = (bands[i] + d.signum() * 0.5).clamp(-RANGE, RANGE);
                changed = true;
            }
        }
        if r.double_clicked() {
            bands[i] = 0.0;
            changed = true;
        }
        let hot = ui.ctx().animate_bool_with_time(r.id.with("hot"), r.hovered() || r.dragged(), 0.15);
        let p = ui.painter();
        p.circle_filled(c, 9.0 + 3.0 * hot + 8.0 * hot, a.gamma_multiply(0.12 * hot));
        p.circle_filled(c, 9.0 + 3.0 * hot, Color32::BLACK);
        p.circle_filled(c, 7.0 + 2.0 * hot, TEXT);
        if hot > 0.01 {
            let label = format!("{:+.1} дБ", bands[i]);
            p.text(c - Vec2::new(0.0, 22.0), egui::Align2::CENTER_BOTTOM, label, font(12.0, 700), TEXT.gamma_multiply(hot));
        }
        let hz = HZ[i];
        let label = if hz >= 1000.0 { format!("{} кГц", hz / 1000.0) } else { format!("{hz} Гц") };
        p.text(egui::pos2(xs[i], rect.bottom() - 16.0), egui::Align2::CENTER_CENTER, label, font(11.5, 600), widgets::lerp_color(DIM, TEXT, hot));
    }
    if changed {
        app.settings.custom = bands;
        app.settings.tone = Tone::Custom;
        app.player.engine.set_eq(bands);
    }
    ui.add_space(10.0);
    ui.horizontal(|ui| {
        ui.label(RichText::new("Тяни точки · колёсико — по полдецибела · двойной клик — в ноль").font(font(12.0, 400)).color(FAINT));
        widgets::right_aligned(ui, |ui| {
            if app.settings.tone != Tone::Flat && widgets::chip(ui, "Сбросить", false).clicked() {
                app.settings.tone = Tone::Flat;
                app.player.engine.set_eq(Tone::Flat.bands(&app.settings.custom));
            }
        });
    });
}

pub fn right_panel(app: &mut App, ui: &mut Ui) {
    let mut open = app.settings.panel != Panel::None && app.page != Page::Playing;
    let was = open;
    egui::Panel::right("right")
        .default_size(340.0)
        .size_range(280.0..=520.0)
        .resizable(true)
        .show_separator_line(false)
        .frame(Frame::new().fill(SIDE).inner_margin(Margin { left: 16, right: 16, top: 58, bottom: 18 }).stroke(Stroke::NONE))
        .show_collapsible(ui, &mut open, |ui| {
            // What it shows: the tab picked, or while it slides away, the last one.
            let tab = if app.settings.panel == Panel::None { app.shown_panel } else { app.settings.panel };
            let since = app.panel_since;
            let now = ui.input(|i| i.time);
            let t = (((now - since) / 0.32) as f32).clamp(0.0, 1.0);
            let e = widgets::ease_out_cubic(t);
            if t < 1.0 {
                ui.ctx().request_repaint();
            }
            ui.horizontal(|ui| {
                for (p, label) in [(Panel::Queue, "Очередь"), (Panel::Lyrics, "Текст")] {
                    if widgets::chip(ui, label, tab == p).clicked() {
                        app.settings.panel = p;
                    }
                }
                widgets::right_aligned(ui, |ui| {
                    if widgets::icon_button(ui, ic::X, 15.0, false, "Скрыть").clicked() {
                        app.settings.panel = Panel::None;
                    }
                });
            });
            ui.add_space(8.0);
            // Tabs slide in from the side they sit on.
            let dir = if tab == Panel::Lyrics { 1.0 } else { -1.0 };
            widgets::slide(ui, e, Vec2::new(dir * (1.0 - e) * 36.0, 0.0), |ui| match tab {
                Panel::Queue => queue(app, ui, since),
                Panel::Lyrics => match app.player.current().cloned() {
                    Some(t) => {
                        app.want_lyrics(&t);
                        let size = app.settings.lyrics_size;
                        super::pages::lyrics_view(app, ui, &t, size, "side-lyrics");
                    }
                    None => widgets::empty(ui, ic::LYRICS, "Ничего не играет", ""),
                },
                Panel::None => {}
            });
        });
    // Dragged shut by its edge.
    if was && !open {
        app.settings.panel = Panel::None;
    }
}

fn queue(app: &mut App, ui: &mut Ui, since: f64) {
    let q = app.player.queue.clone();
    let cur = app.player.index;
    if q.is_empty() {
        widgets::empty(ui, ic::QUEUE, "Очередь пуста", "Двойной клик по песне — слушать");
        return;
    }
    ui.horizontal(|ui| {
        let left = cur.map(|c| q.len().saturating_sub(c + 1)).unwrap_or(q.len());
        ui.label(RichText::new(format!("Дальше: {left}{}", if app.player.wave { " · Muse Wave" } else { "" })).color(DIM));
        widgets::right_aligned(ui, |ui| {
            if ui.small_button("Очистить").clicked() {
                if let Some(c) = cur {
                    let keep = app.player.queue[c].clone();
                    app.player.queue = vec![keep];
                    app.player.index = Some(0);
                } else {
                    app.player.queue.clear();
                }
                app.player.wave = false;
            }
        });
    });
    ui.add_space(4.0);
    let mut out = None;
    let start = cur.unwrap_or(0);
    egui::ScrollArea::vertical().id_salt("queue").auto_shrink([false, false]).show_rows(ui, 52.0, q.len() - start, |ui, range| {
        for k in range {
            widgets::appear(ui, widgets::fx(ui, since, k), |ui| {
                let i = start + k;
                let t = &q[i];
                let w = ui.available_width();
                let (rect, resp) = ui.allocate_exact_size(Vec2::new(w, 52.0), Sense::click());
                let on = Some(i) == cur;
                let h = ui.ctx().animate_bool_with_time(resp.id.with("h"), resp.hovered(), 0.14);
                let bg = if on { 14.0 } else { 8.0 * h };
                if bg > 0.2 {
                    ui.painter().rect_filled(rect, CornerRadius::same(12), Color32::from_white_alpha(bg as u8));
                }
                let c = Rect::from_min_size(rect.min + Vec2::new(6.0, 6.0), Vec2::splat(40.0));
                widgets::paint_cover(ui, &mut app.images, Some(t), c, 9, false);
                if on {
                    ui.painter().rect_filled(c, CornerRadius::same(9), Color32::from_black_alpha(150));
                    widgets::eq_bars(ui.painter(), c.center(), 14.0, Color32::WHITE, ui.input(|i| i.time), app.player.playing());
                }
                let tf = font(14.0, if on { 700 } else { 500 });
                let sf = font(12.0, 400);
                let tw = rect.width() - 110.0;
                let p = ui.painter();
                p.text(c.right_center() + Vec2::new(10.0, -8.0), egui::Align2::LEFT_CENTER, widgets::elide(ui, &t.title, &tf, tw), tf, TEXT);
                p.text(c.right_center() + Vec2::new(10.0, 9.0), egui::Align2::LEFT_CENTER, widgets::elide(ui, &t.artist, &sf, tw), sf.clone(), DIM);
                p.text(rect.right_center() - Vec2::new(8.0, 0.0), egui::Align2::RIGHT_CENTER, t.length(), sf, FAINT);
                if !on && resp.clicked() {
                    out = Some(Act::Jump(i));
                } else if on && resp.double_clicked() && !app.player.playing() {
                    out = Some(Act::Toggle);
                }
                resp.context_menu(|ui| {
                    if !on && ui.button("Играть сейчас").clicked() {
                        out = Some(Act::Jump(i));
                        ui.close();
                    }
                    if ui.button("Убрать из очереди").clicked() {
                        out = Some(Act::Dequeue(i));
                        ui.close();
                    }
                    if i > start + 1 && ui.button("Выше").clicked() {
                        app.player.move_item(i, i - 1);
                        ui.close();
                    }
                    if i + 1 < q.len() && i > start && ui.button("Ниже").clicked() {
                        app.player.move_item(i, i + 1);
                        ui.close();
                    }
                });
            });
        }
    });
    if let Some(a) = out {
        app.act(a);
    }
}
