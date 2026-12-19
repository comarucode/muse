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
    let line = Rect::from_min_max(egui::pos2(r.left(), y - 2.0), egui::pos2(r.right(), y + 2.0));
    let v = if app.settings.muted { 0.0 } else { app.settings.volume };
    ui.painter().rect_filled(line, CornerRadius::same(2), Color32::from_gray(48));
    ui.painter().rect_filled(Rect::from_min_max(line.min, egui::pos2(line.left() + line.width() * v, line.bottom())), CornerRadius::same(2), if resp.hovered() || resp.dragged() { accent(ui) } else { TEXT });
    if resp.hovered() || resp.dragged() {
        ui.painter().circle_filled(egui::pos2(line.left() + line.width() * v, y), 6.0, TEXT);
    }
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
    let vi = if v <= 0.001 { ic::VOL_OFF } else if v < 0.45 { ic::VOL_LOW } else { ic::VOL_HIGH };
    if widgets::icon_button(ui, vi, 18.0, false, &format!("Громкость {}%", (v * 100.0).round())).clicked() {
        app.settings.muted = !app.settings.muted;
    }
    ui.add_space(4.0);
    // Output.
    let out = widgets::icon_button(ui, ic::SPEAKER, 18.0, app.settings.device.is_some(), "Куда выводить звук");
    egui::Popup::menu(&out).show(|ui| {
        ui.set_min_width(260.0);
        ui.label(RichText::new("Куда выводить звук").font(font(15.0, 700)));
        ui.add_space(4.0);
        if ui.selectable_label(app.settings.device.is_none(), "Как в системе").clicked() {
            app.settings.device = None;
            app.player.engine.set_device(None);
        }
        for d in app.devices.clone() {
            if ui.selectable_label(app.settings.device.as_deref() == Some(&d), &d).clicked() {
                app.settings.device = Some(d.clone());
                app.player.engine.set_device(Some(d));
            }
        }
        ui.separator();
        if ui.button("Обновить список").clicked() {
            app.devices = crate::audio::engine::devices();
        }
    });
    if out.clicked() {
        app.devices = crate::audio::engine::devices();
    }
    // Equalizer.
    let eq = widgets::icon_button(ui, ic::EQ, 18.0, app.settings.tone != Tone::Flat, "Эквалайзер");
    egui::Popup::from_toggle_button_response(&eq).close_behavior(egui::PopupCloseBehavior::CloseOnClickOutside).show(|ui| equalizer(app, ui));
    // Lyrics and queue.
    if widgets::icon_button(ui, ic::QUEUE, 18.0, app.settings.panel == Panel::Queue, "Очередь (Ctrl+Q)").clicked() {
        app.settings.panel = if app.settings.panel == Panel::Queue { Panel::None } else { Panel::Queue };
    }
    if widgets::icon_button(ui, ic::LYRICS, 18.0, app.settings.panel == Panel::Lyrics, "Текст песни (Ctrl+T)").clicked() {
        app.settings.panel = if app.settings.panel == Panel::Lyrics { Panel::None } else { Panel::Lyrics };
    }
    // Sleep timer and more.
    let sleeping = app.player.sleep != Sleep::Off;
    let more = widgets::icon_button(ui, ic::TIMER, 18.0, sleeping, &match app.player.sleep_left() {
        Some(d) => format!("Таймер сна: ещё {} мин", d.as_secs().div_ceil(60)),
        None if app.player.sleep == Sleep::EndOfSong => "Таймер сна: до конца песни".into(),
        None => "Таймер сна".into(),
    });
    egui::Popup::menu(&more).show(|ui| {
        ui.set_min_width(200.0);
        ui.label(RichText::new("Таймер сна").font(font(15.0, 700)));
        for m in [15u64, 30, 45, 60, 90] {
            if ui.button(format!("Через {m} минут")).clicked() {
                app.player.sleep = Sleep::At(Instant::now() + Duration::from_secs(m * 60));
                app.toast(format!("Muse остановится через {m} минут"));
                ui.close();
            }
        }
        if ui.button("В конце песни").clicked() {
            app.player.sleep = Sleep::EndOfSong;
            ui.close();
        }
        if sleeping && ui.button("Выключить таймер").clicked() {
            app.player.sleep = Sleep::Off;
            ui.close();
        }
    });
}

fn equalizer(app: &mut App, ui: &mut Ui) {
    ui.set_width(360.0);
    ui.label(job("Эквалайзер", font(18.0, 700), TEXT, -0.3));
    ui.add_space(6.0);
    ui.horizontal_wrapped(|ui| {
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
    ui.add_space(10.0);
    let mut bands = app.settings.tone.bands(&app.settings.custom);
    let mut changed = false;
    ui.horizontal(|ui| {
        for (i, hz) in HZ.iter().enumerate() {
            ui.allocate_ui_with_layout(Vec2::new(60.0, 200.0), egui::Layout::top_down(egui::Align::Center), |ui| {
                ui.set_width(60.0);
                let r = band_slider(ui, &mut bands[i]);
                if r.changed() {
                    changed = true;
                }
                if r.double_clicked() {
                    bands[i] = 0.0;
                    changed = true;
                }
                let label = if *hz >= 1000.0 { format!("{} кГц", hz / 1000.0) } else { format!("{hz} Гц") };
                ui.label(RichText::new(label).size(11.0).color(DIM));
                ui.label(RichText::new(format!("{:+.1}", bands[i])).size(11.0).color(FAINT));
            });
        }
    });
    if changed {
        app.settings.custom = bands;
        app.settings.tone = Tone::Custom;
        app.player.engine.set_eq(bands);
    }
    ui.add_space(4.0);
    ui.label(RichText::new("Двойной клик по ползунку — в ноль").size(11.5).color(FAINT));
}

pub fn right_panel(app: &mut App, ui: &mut Ui) {
    if app.settings.panel == Panel::None || app.page == Page::Playing {
        return;
    }
    egui::Panel::right("right")
        .default_size(340.0)
        .size_range(280.0..=520.0)
        .resizable(true)
        .show_separator_line(false)
        .frame(Frame::new().fill(SIDE).inner_margin(Margin::symmetric(16, 18)).stroke(Stroke::NONE))
        .show(ui, |ui| {
            ui.horizontal(|ui| {
                for (p, label) in [(Panel::Queue, "Очередь"), (Panel::Lyrics, "Текст")] {
                    let on = app.settings.panel == p;
                    if widgets::chip(ui, label, on).clicked() {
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
            match app.settings.panel {
                Panel::Queue => queue(app, ui),
                Panel::Lyrics => match app.player.current().cloned() {
                    Some(t) => {
                        app.want_lyrics(&t);
                        let size = app.settings.lyrics_size;
                        super::pages::lyrics_view(app, ui, &t, size, "side-lyrics");
                    }
                    None => widgets::empty(ui, ic::LYRICS, "Ничего не играет", ""),
                },
                Panel::None => {}
            }
        });
}

fn queue(app: &mut App, ui: &mut Ui) {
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
            let i = start + k;
            let t = &q[i];
            let w = ui.available_width();
            let (rect, resp) = ui.allocate_exact_size(Vec2::new(w, 52.0), Sense::click());
            let on = Some(i) == cur;
            if on {
                ui.painter().rect_filled(rect, CornerRadius::same(12), Color32::from_white_alpha(14));
            } else if resp.hovered() {
                ui.painter().rect_filled(rect, CornerRadius::same(12), Color32::from_white_alpha(8));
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
            if resp.double_clicked() || (resp.clicked() && !on) {
                out = Some(Act::Jump(i));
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
        }
    });
    if let Some(a) = out {
        app.act(a);
    }
}

/// A tall EQ fader: a thin rail, a fill from the zero line and a round knob.
fn band_slider(ui: &mut Ui, v: &mut f32) -> egui::Response {
    let (rect, mut r) = ui.allocate_exact_size(Vec2::new(44.0, 150.0), Sense::click_and_drag());
    let top = rect.top() + 10.0;
    let bottom = rect.bottom() - 10.0;
    let y_of = |g: f32| bottom - (g + RANGE) / (2.0 * RANGE) * (bottom - top);
    if r.dragged() || r.drag_started() {
        if let Some(p) = r.interact_pointer_pos() {
            let g = ((bottom - p.y) / (bottom - top) * 2.0 * RANGE - RANGE).clamp(-RANGE, RANGE);
            let g = (g * 2.0).round() / 2.0;
            if g != *v {
                *v = g;
                r.mark_changed();
            }
        }
    }
    if r.hovered() {
        let d: f32 = ui.input(|i| i.events.iter().map(|e| if let egui::Event::MouseWheel { delta, .. } = e { delta.y } else { 0.0 }).sum());
        if d != 0.0 {
            *v = (*v + d.signum() * 0.5).clamp(-RANGE, RANGE);
            r.mark_changed();
        }
    }
    let p = ui.painter();
    let x = rect.center().x;
    let a = accent_color();
    p.line_segment([egui::pos2(x, top), egui::pos2(x, bottom)], Stroke::new(4.0, Color32::from_gray(48)));
    let zero = y_of(0.0);
    p.line_segment([egui::pos2(x - 9.0, zero), egui::pos2(x + 9.0, zero)], Stroke::new(1.0, Color32::from_gray(70)));
    let y = y_of(*v);
    p.line_segment([egui::pos2(x, zero), egui::pos2(x, y)], Stroke::new(4.0, a));
    let hot = r.hovered() || r.dragged();
    p.circle_filled(egui::pos2(x, y), if hot { 9.0 } else { 7.5 }, if hot { Color32::WHITE } else { TEXT });
    r.on_hover_cursor(egui::CursorIcon::ResizeVertical)
}
