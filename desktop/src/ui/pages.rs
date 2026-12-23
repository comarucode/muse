//! The sidebar and the pages in the middle.

use std::collections::HashSet;
use std::time::Duration;

use egui::{Align, Color32, CornerRadius, FontId, Frame, Layout, Margin, Rect, RichText, Sense, Stroke, Ui, Vec2};

use super::planet;
use super::theme::*;
use super::widgets::{self, ic, icon_font, icon_text, pill, Act, RowCtx};
use super::{App, Backdrop, Dialog, Found, ImportTarget, LyricsState, Page, SourcePick};
use crate::model::{time, Track};
use crate::sources::lyrics::{self, Lyrics};

/// A line of the sidebar. The chosen one is lit by the sliding pill drawn
/// under it, so here only the icon and the words change.
fn nav(ui: &mut Ui, icon: char, label: &str, on: bool) -> egui::Response {
    let (rect, resp) = ui.allocate_exact_size(Vec2::new(ui.available_width(), 42.0), Sense::click());
    let h = ui.ctx().animate_bool_with_time(resp.id.with("hov"), resp.hovered(), 0.15);
    let k = ui.ctx().animate_bool_with_time(resp.id.with("on"), on, 0.25);
    let p = ui.painter();
    if h > 0.0 && !on {
        p.rect_filled(rect, CornerRadius::same(12), Color32::from_white_alpha((7.0 * h) as u8));
    }
    let col = widgets::lerp_color(DIM, TEXT, h.max(k));
    p.text(egui::pos2(rect.left() + 24.0, rect.center().y), egui::Align2::CENTER_CENTER, icon.to_string(), icon_font(20.0, on), col);
    p.text(egui::pos2(rect.left() + 48.0, rect.center().y), egui::Align2::LEFT_CENTER, label, font(15.0, if on { 600 } else { 500 }), col);
    resp.on_hover_cursor(egui::CursorIcon::PointingHand)
}

fn small_nav(ui: &mut Ui, images: &mut super::images::Images, art: Option<&str>, seed: i64, label: &str, sub: &str, on: bool) -> egui::Response {
    let (rect, resp) = ui.allocate_exact_size(Vec2::new(ui.available_width(), 54.0), Sense::click());
    let h = ui.ctx().animate_bool_with_time(resp.id.with("hov"), resp.hovered(), 0.15);
    if on {
        ui.painter().rect_filled(rect, CornerRadius::same(12), Color32::from_white_alpha(16));
    } else if h > 0.0 {
        ui.painter().rect_filled(rect, CornerRadius::same(12), Color32::from_white_alpha((7.0 * h) as u8));
    }
    let c = Rect::from_min_size(rect.min + Vec2::new(8.0, 7.0), Vec2::splat(40.0));
    widgets::paint_cover_seed(ui, images, art, seed, c, 10, false);
    let tf = font(14.0, if on { 600 } else { 500 });
    let sf = font(12.0, 400);
    let w = rect.width() - 66.0;
    let p = ui.painter();
    p.text(egui::pos2(c.right() + 11.0, rect.center().y - 9.0), egui::Align2::LEFT_CENTER, widgets::elide(ui, label, &tf, w), tf, TEXT);
    p.text(egui::pos2(c.right() + 11.0, rect.center().y + 10.0), egui::Align2::LEFT_CENTER, widgets::elide(ui, sub, &sf, w), sf, DIM);
    resp.on_hover_cursor(egui::CursorIcon::PointingHand)
}

/// «Любимое» has its own tile: a heart on a white-to-grey gradient.
fn liked_tile(ui: &Ui, rect: Rect) {
    let p = ui.painter().with_clip_rect(rect.intersect(ui.clip_rect()));
    p.rect_filled(rect, CornerRadius::same(10), Color32::from_gray(26));
    widgets::radial(&p, rect.left_top() + Vec2::splat(6.0), rect.width() * 1.1, Color32::from_white_alpha(70));
    p.text(rect.center(), egui::Align2::CENTER_CENTER, ic::HEART.to_string(), icon_font(rect.width() * 0.46, true), TEXT);
}

pub fn sidebar(app: &mut App, ui: &mut Ui) {
    egui::Panel::left("side")
        .exact_size(256.0)
        .resizable(false)
        .frame(Frame::new().fill(SIDE).inner_margin(Margin { left: 14, right: 14, top: 22, bottom: 12 }))
        .show(ui, |ui| {
            // A hairline between the sidebar and the page.
            let full = ui.max_rect();
            ui.painter().vline(full.right() + 13.5, full.y_range().expand(30.0), Stroke::new(1.0, Color32::from_white_alpha(10)));
            ui.horizontal(|ui| {
                ui.add_space(10.0);
                ui.label(job("Muse", font(30.0, 800), TEXT, -1.4));
                let t = ui.input(|i| i.time) as f32;
                let (r, _) = ui.allocate_exact_size(Vec2::new(14.0, 30.0), Sense::hover());
                // A tiny moon running round the wordmark's dot.
                let c = egui::pos2(r.left() + 3.0, r.bottom() - 9.0);
                ui.painter().circle_filled(c, 3.0, accent_color());
                if app.player.playing() {
                    ui.painter().circle_filled(c + Vec2::angled(t * 2.2) * 7.0, 1.2, Color32::from_white_alpha(150));
                }
            });
            ui.add_space(16.0);
            // Search, as a pill to click.
            let (rect, resp) = ui.allocate_exact_size(Vec2::new(ui.available_width(), 42.0), Sense::click());
            let h = ui.ctx().animate_bool_with_time(resp.id.with("hov"), resp.hovered() || app.page == Page::Search, 0.15);
            let p = ui.painter();
            p.rect_filled(rect, CornerRadius::same(21), widgets::lerp_color(Color32::from_gray(17), Color32::from_gray(26), h));
            p.rect_stroke(rect, CornerRadius::same(21), Stroke::new(1.0, Color32::from_white_alpha(14)), egui::StrokeKind::Inside);
            p.text(rect.left_center() + Vec2::new(22.0, 0.0), egui::Align2::CENTER_CENTER, ic::SEARCH.to_string(), icon_font(17.0, false), DIM);
            p.text(rect.left_center() + Vec2::new(42.0, 0.0), egui::Align2::LEFT_CENTER, "Поиск", font(14.5, 500), DIM);
            p.text(rect.right_center() - Vec2::new(16.0, 0.0), egui::Align2::RIGHT_CENTER, "Ctrl F", font(11.5, 600), FAINT);
            if resp.on_hover_cursor(egui::CursorIcon::Text).clicked() {
                app.go(Page::Search);
                app.focus_search = 3;
            }
            ui.add_space(12.0);
            let page = app.page.clone();
            // The pill under the chosen line slides from line to line.
            let slot = ui.painter().add(egui::Shape::Noop);
            let mut lit: Option<Rect> = None;
            let item = |ui: &mut Ui, icon: char, label: &str, target: Page, lit: &mut Option<Rect>| -> bool {
                let on = page == target;
                let r = nav(ui, icon, label, on);
                if on {
                    *lit = Some(r.rect);
                }
                r.clicked()
            };
            if item(ui, ic::HOME, "Главная", Page::Home, &mut lit) {
                app.go(Page::Home);
            }
            if item(ui, ic::PLAYLIST, "Сейчас играет", Page::Playing, &mut lit) {
                app.go(Page::Playing);
            }
            if item(ui, ic::IMPORT, "Импорт", Page::Import, &mut lit) {
                app.go(Page::Import);
            }
            let id = egui::Id::new("nav-pill");
            match lit {
                Some(r) => {
                    let y = ui.ctx().animate_value_with_time(id.with("y"), r.top(), 0.28);
                    let a = ui.ctx().animate_value_with_time(id.with("a"), 1.0, 0.2);
                    let pr = Rect::from_min_size(egui::pos2(r.left(), y), r.size());
                    ui.painter().set(slot, egui::Shape::rect_filled(pr, CornerRadius::same(12), Color32::from_white_alpha((18.0 * a) as u8)));
                    let bar = Rect::from_min_size(egui::pos2(pr.left(), pr.center().y - 9.0), Vec2::new(3.0, 18.0));
                    ui.painter().rect_filled(bar, CornerRadius::same(2), accent_color().gamma_multiply(a));
                }
                None => {
                    ui.ctx().animate_value_with_time(id.with("a"), 0.0, 0.2);
                }
            }
            ui.add_space(18.0);
            ui.horizontal(|ui| {
                ui.add_space(12.0);
                ui.label(job("МЕДИАТЕКА", font(11.5, 700), FAINT, 1.6));
                widgets::right_aligned(ui, |ui| {
                    if widgets::icon_button(ui, ic::PLUS, 16.0, false, "Новый плейлист").clicked() {
                        app.dialog = Some(Dialog::NewPlaylist { name: String::new(), tracks: vec![] });
                    }
                });
            });
            ui.add_space(4.0);
            let room = (ui.available_height() - 54.0).max(80.0);
            egui::ScrollArea::vertical().max_height(room).auto_shrink([false, false]).show(ui, |ui| {
                let liked_n = app.lib.liked.len();
                let r = small_nav(ui, &mut app.images, None, 0, "Любимое", &widgets_songs(liked_n), page == Page::Liked);
                liked_tile(ui, Rect::from_min_size(r.rect.min + Vec2::new(8.0, 7.0), Vec2::splat(40.0)));
                if r.clicked() {
                    app.go(Page::Liked);
                }
                let local_n = app.lib.local.len();
                let first_local = app.lib.local.first().map(|t| t.id).unwrap_or(3);
                if small_nav(ui, &mut app.images, None, first_local, "Мои файлы", &format!("С диска · {local_n}"), page == Page::Local).clicked() {
                    app.go(Page::Local);
                }
                let hist = app.lib.history.first().cloned();
                if small_nav(ui, &mut app.images, hist.as_ref().and_then(|t| t.art.as_deref()), hist.as_ref().map(|t| t.id).unwrap_or(5), "Недавнее", "Что дослушано", page == Page::History).clicked() {
                    app.go(Page::History);
                }
                let lists: Vec<(u64, String, usize, Option<Track>)> =
                    app.lib.playlists.iter().map(|p| (p.id, p.title.clone(), p.tracks.len(), p.tracks.iter().find(|t| t.art.is_some()).or(p.tracks.first()).cloned())).collect();
                for (id, title, n, first) in lists {
                    let art = first.as_ref().and_then(|t| t.art.clone());
                    let r = small_nav(ui, &mut app.images, art.as_deref(), id as i64, &title, &format!("Плейлист · {n}"), page == Page::Playlist(id));
                    if r.clicked() {
                        app.go(Page::Playlist(id));
                    }
                    r.context_menu(|ui| {
                        if ui.button("Переименовать").clicked() {
                            app.dialog = Some(Dialog::Rename { id, name: title.clone() });
                            ui.close();
                        }
                        if ui.button("Сохранить файлом .muse").clicked() {
                            if let Some(p) = app.lib.playlist(id).cloned() {
                                app.export(&p.title, &p.tracks);
                            }
                            ui.close();
                        }
                        if ui.button("Удалить").clicked() {
                            app.dialog = Some(Dialog::Delete { id });
                            ui.close();
                        }
                    });
                }
                ui.add_space(8.0);
            });
            ui.add_space(6.0);
            if page == Page::Settings {
                let r = Rect::from_min_size(ui.cursor().min, Vec2::new(ui.available_width(), 42.0));
                ui.painter().rect_filled(r, CornerRadius::same(12), Color32::from_white_alpha(18));
                ui.painter().rect_filled(Rect::from_min_size(egui::pos2(r.left(), r.center().y - 9.0), Vec2::new(3.0, 18.0)), CornerRadius::same(2), accent_color());
            }
            if nav(ui, ic::GEAR, "Настройки", page == Page::Settings).clicked() {
                app.go(Page::Settings);
            }
        });
}

fn widgets_songs(n: usize) -> String {
    if n == 0 {
        "Пока пусто".into()
    } else {
        songs(n)
    }
}

fn row_ctx_data(app: &App) -> (HashSet<i64>, Vec<(u64, String)>) {
    (app.lib.liked.iter().map(|t| t.id).collect(), app.lib.playlists.iter().map(|p| (p.id, p.title.clone())).collect())
}

/// Everything a song row needs to know about the app.
fn rc<'a>(app: &App, ui: &Ui, liked: &'a HashSet<i64>, playlists: &'a [(u64, String)], in_playlist: Option<u64>, local: bool) -> RowCtx<'a> {
    RowCtx { liked, playing: app.player.current().map(|t| t.id), playlists, in_playlist, local, since: app.page_since, time: ui.input(|i| i.time), moving: app.player.playing() }
}

pub fn central(app: &mut App, ui: &mut Ui) {
    let full_bleed = matches!(app.page, Page::Home | Page::Playing);
    egui::CentralPanel::no_frame()
        .frame(Frame::new().fill(BG).inner_margin(Margin { left: 32, right: 26, top: if full_bleed { 0 } else { 58 }, bottom: 0 }))
        .show(ui, |ui| {
            let m = ui.max_rect();
            let whole = Rect::from_min_max(egui::pos2(m.left() - 32.0, m.top() - if full_bleed { 0.0 } else { 58.0 }), egui::pos2(m.right() + 26.0, m.bottom()));
            // Other pages keep a faint trace of the cover's colour at the top.
            if app.player.current().is_some() && !full_bleed {
                let top = Rect::from_min_max(whole.min, egui::pos2(whole.right(), whole.top() + 340.0_f32.min(whole.height())));
                widgets::vgradient(ui.painter(), top, app.glow().gamma_multiply(0.14), Color32::TRANSPARENT);
            }
            // The page slides in a little each time it changes.
            let now = ui.input(|i| i.time);
            let t = ((now - app.page_since) / 0.38) as f32;
            let fx = if t >= 1.0 {
                widgets::Fx::DONE
            } else {
                ui.ctx().request_repaint();
                let e = widgets::ease_out_cubic(t);
                widgets::Fx { a: e, dy: (1.0 - e) * 14.0 }
            };
            widgets::appear(ui, fx, |ui| match app.page.clone() {
                Page::Home => home(app, ui),
                Page::Search => search(app, ui),
                Page::Liked => {
                    let list = app.lib.liked.clone();
                    list_page(app, ui, "ЛЮБИМОЕ", "Любимое", &format!("{} · сердце в любом списке добавляет сюда", count(&list)), list, None, false);
                }
                Page::Local => local(app, ui),
                Page::History => {
                    let list = app.lib.history.clone();
                    list_page(app, ui, "ИСТОРИЯ", "Недавнее", "Что дослушано до конца или дольше полуминуты", list, None, false);
                }
                Page::Playlist(id) => match app.lib.playlist(id).cloned() {
                    Some(p) => list_page(app, ui, "ПЛЕЙЛИСТ", &p.title, &count(&p.tracks), p.tracks, Some(id), false),
                    None => widgets::empty(ui, ic::PLAYLIST, "Плейлиста больше нет", ""),
                },
                Page::View(..) => view(app, ui),
                Page::Import => import(app, ui),
                Page::Settings => settings(app, ui),
                Page::Playing => playing(app, ui),
            });
            // Back, floating over the page.
            if app.can_go_back() {
                let r = Rect::from_min_size(whole.min + Vec2::new(24.0, 14.0), Vec2::splat(36.0));
                let resp = ui.interact(r, ui.id().with("back"), Sense::click()).on_hover_text("Назад (Esc)");
                let h = ui.ctx().animate_bool_with_time(resp.id.with("h"), resp.hovered(), 0.15);
                let p = ui.painter();
                p.circle_filled(r.center(), 18.0, Color32::from_rgba_premultiplied(14, 14, 16, 220));
                p.circle_stroke(r.center(), 18.0, Stroke::new(1.0, Color32::from_white_alpha(18 + (20.0 * h) as u8)));
                p.text(r.center(), egui::Align2::CENTER_CENTER, ic::BACK.to_string(), icon_font(17.0, false), widgets::lerp_color(DIM, TEXT, h));
                if resp.on_hover_cursor(egui::CursorIcon::PointingHand).clicked() {
                    app.go_back();
                }
            }
        });
}

/// «1 песня», «3 песни», «12 песен».
pub fn songs(n: usize) -> String {
    let word = match (n % 10, n % 100) {
        (1, x) if x != 11 => "песня",
        (2..=4, x) if !(12..=14).contains(&x) => "песни",
        _ => "песен",
    };
    format!("{n} {word}")
}

fn count(list: &[Track]) -> String {
    let secs: i64 = list.iter().map(|t| t.seconds.max(0)).sum();
    let n = list.len();
    if secs >= 3600 {
        format!("{} · {} ч {} мин", songs(n), secs / 3600, secs / 60 % 60)
    } else {
        format!("{} · {} мин", songs(n), secs / 60)
    }
}

/// The head of a list page: a big cover washed in its colour, a small
/// upper-case kind, the title in ExtraBold, and the round play button.
fn header(app: &mut App, ui: &mut Ui, kind: &str, title: &str, sub: &str, list: &[Track], art_of: Option<&Track>, seed: i64) -> (bool, bool) {
    let mut play = false;
    let mut shuffle = false;
    let art = art_of.or(list.iter().find(|t| t.art.is_some())).and_then(|t| t.art.clone());
    // The colour of the cover behind the head.
    let tint = art.as_deref().and_then(|a| app.images.tint(a)).unwrap_or(Color32::from_gray(70));
    let m = ui.max_rect();
    let wash = Rect::from_min_max(egui::pos2(m.left() - 32.0, m.top() - 58.0), egui::pos2(m.right() + 26.0, m.top() + 300.0));
    widgets::vgradient(ui.painter(), wash, tint.gamma_multiply(0.42), Color32::TRANSPARENT);
    let side = 210.0;
    ui.horizontal(|ui| {
        let (r, _) = ui.allocate_exact_size(Vec2::splat(side), Sense::hover());
        let sh = egui::Shadow { offset: [0, 18], blur: 48, spread: 0, color: Color32::from_black_alpha(200) };
        ui.painter().add(sh.as_shape(r, CornerRadius::same(20)));
        widgets::paint_cover_seed(ui, &mut app.images, art.as_deref(), art_of.or(list.first()).map(|t| t.id).unwrap_or(seed), r, 20, true);
        ui.add_space(26.0);
        ui.vertical(|ui| {
            ui.add_space(34.0);
            ui.label(job(kind, font(12.0, 700), Color32::from_white_alpha(170), 2.0));
            ui.add_space(4.0);
            let size = if title.chars().count() > 22 { 38.0 } else { 52.0 };
            ui.add(egui::Label::new(job(title, font(size, 800), TEXT, -size * 0.04)).truncate());
            ui.add_space(2.0);
            ui.label(RichText::new(sub).font(font(14.5, 400)).color(DIM));
            ui.add_space(16.0);
            ui.horizontal(|ui| {
                if !list.is_empty() {
                    let (r, _) = ui.allocate_exact_size(Vec2::splat(56.0), Sense::hover());
                    let playing_this = app.player.playing() && app.player.current().is_some_and(|c| list.iter().any(|t| t.id == c.id));
                    if widgets::round_play(ui, ("head", title), r.center(), 56.0, playing_this, false).clicked() {
                        if playing_this {
                            app.player.toggle();
                        } else {
                            play = true;
                        }
                    }
                    ui.add_space(10.0);
                    ui.vertical(|ui| {
                        ui.add_space(7.0);
                        shuffle = pill(ui, Some(ic::SHUFFLE), "Вперемешку", false).clicked();
                    });
                }
            });
        });
    });
    ui.add_space(22.0);
    (play, shuffle)
}

#[allow(clippy::too_many_arguments)]
fn list_page(app: &mut App, ui: &mut Ui, kind: &str, title: &str, sub: &str, list: Vec<Track>, playlist: Option<u64>, local: bool) {
    let seed = playlist.map(|p| p as i64).unwrap_or(if local { 3 } else { 11 });
    let (play, shuffle) = header(app, ui, kind, title, sub, &list, list.iter().find(|t| t.art.is_some()), seed);
    if play {
        app.player.set_shuffle(false);
        app.player.play_list(list.clone(), 0);
    }
    if shuffle {
        let mut l = list.clone();
        use rand::seq::SliceRandom;
        l.shuffle(&mut rand::rng());
        app.player.play_list(l, 0);
    }
    ui.horizontal(|ui| {
        if !list.is_empty() {
            if widgets::icon_button(ui, ic::QUEUE, 19.0, false, "В очередь").clicked() {
                app.act(Act::Enqueue(list.clone()));
            }
            if widgets::icon_button(ui, ic::EXPORT, 19.0, false, "Сохранить файлом .muse — откроется в Muse на телефоне и на другом компьютере").clicked() {
                app.export(title, &list);
            }
        }
        if let Some(id) = playlist {
            if widgets::icon_button(ui, ic::PENCIL, 19.0, false, "Переименовать").clicked() {
                app.dialog = Some(Dialog::Rename { id, name: title.to_string() });
            }
            if widgets::icon_button(ui, ic::TRASH, 19.0, false, "Удалить плейлист").clicked() {
                app.dialog = Some(Dialog::Delete { id });
            }
        }
    });
    ui.add_space(6.0);
    if list.is_empty() {
        let (i, t, s) = if playlist.is_some() {
            (ic::PLAYLIST, "Пока пусто", "Правый клик по песне → «Добавить в плейлист»")
        } else if local {
            (ic::FOLDER, "Здесь будут твои файлы", "Перетащи в окно MP3, M4A, FLAC, OGG или WAV, или целую папку")
        } else {
            (ic::HEART, "Пока пусто", "Найди что-нибудь в поиске")
        };
        widgets::empty(ui, i, t, s);
        return;
    }
    let (liked, playlists) = row_ctx_data(app);
    let rc = rc(app, ui, &liked, &playlists, playlist, local);
    let mut out = None;
    widgets::track_table(ui, &mut app.images, &list, &rc, title, &mut out);
    if let Some(a) = out {
        app.act(a);
    }
}

fn local(app: &mut App, ui: &mut Ui) {
    let list = app.lib.local.clone();
    list_page(app, ui, "С ДИСКА", "Мои файлы", &format!("{} · играют прямо с диска, никуда не копируются", count(&list)), list, None, true);
    let r = ui.max_rect();
    let mut child = ui.new_child(egui::UiBuilder::new().max_rect(Rect::from_min_size(egui::pos2(r.right() - 330.0, r.top() + 150.0), Vec2::new(330.0, 44.0))).layout(Layout::right_to_left(Align::Center)));
    if pill(&mut child, Some(ic::FOLDER), "Папку", false).clicked() {
        if let Some(dir) = rfd::FileDialog::new().pick_folder() {
            app.add_files(vec![dir], false);
        }
    }
    if pill(&mut child, Some(ic::FILE), "Добавить файлы", false).clicked() {
        if let Some(files) = rfd::FileDialog::new().add_filter("Музыка", &["mp3", "m4a", "mp4", "aac", "flac", "ogg", "oga", "wav", "aif", "aiff", "mka", "webm", "caf"]).pick_files() {
            app.add_files(files, false);
        }
    }
}

fn hello() -> &'static str {
    let secs = crate::model::now_secs() as i64 + local_offset();
    match (secs / 3600).rem_euclid(24) {
        5..=11 => "Доброе утро",
        12..=17 => "Добрый день",
        18..=22 => "Добрый вечер",
        _ => "Доброй ночи",
    }
}

/// The top of the home page, as on the phone: the planet, «Muse Wave» in
/// ExtraBold, a line about it and the white play button.
fn hero(app: &mut App, ui: &mut Ui) {
    let w = ui.available_width();
    let m = ui.max_rect();
    let wide = w > 860.0;
    // Wide: the planet on the right, the words on the left. Narrow: the
    // planet above the words, as on the phone.
    let (h, plan_h) = if wide { ((w * 0.4).clamp(400.0, 540.0), 0.0) } else { let ph = (w * 0.62).clamp(260.0, 360.0); (ph + 230.0, ph) };
    let (rect, _) = ui.allocate_exact_size(Vec2::new(w, h), Sense::hover());
    let canvas = Rect::from_min_max(egui::pos2(m.left() - 32.0, rect.top()), egui::pos2(m.right() + 26.0, if wide { rect.bottom() } else { rect.top() + plan_h + 40.0 }));
    let (scale, centre) = if wide {
        let scale = (h * 1.2).min(canvas.width() * 0.5);
        let r = 0.275 * scale;
        (scale, egui::pos2(canvas.right() - (r * 1.85).max(canvas.width() * 0.27), canvas.center().y + 6.0))
    } else {
        let scale = (w * 0.8).min(plan_h * 1.45);
        (scale, egui::pos2(canvas.center().x, rect.top() + plan_h * 0.55))
    };
    let shift = centre - canvas.center();
    let lively = app.player.wave && app.player.playing();
    let model = app.settings.planet;
    let tint = if app.settings.accent == 0xFFFFFF { Color32::WHITE } else { accent_color() };
    let mut motion = app.orbs.remove("hero").unwrap_or_default();
    if app.planet.failed() {
        // No shader on this machine: still a planet, drawn by hand.
        fallback_planet(ui, centre, scale * 0.275);
    } else {
        planet::show(ui, &app.planet, &mut motion, canvas, planet::Look { model, lively, tint, scale: Some(scale), shift, edge: 0.05, ..Default::default() });
    }
    app.orbs.insert("hero", motion);
    let x = rect.left() + 4.0;
    let base = if wide {
        // Dark under the words so they always read over the rings.
        let mut mesh = egui::Mesh::default();
        let l = Rect::from_min_max(canvas.min, egui::pos2(canvas.left() + canvas.width() * 0.6, canvas.bottom()));
        let (c0, c1) = (Color32::from_black_alpha(225), Color32::TRANSPARENT);
        mesh.colored_vertex(l.left_top(), c0);
        mesh.colored_vertex(l.right_top(), c1);
        mesh.colored_vertex(l.left_bottom(), c0);
        mesh.colored_vertex(l.right_bottom(), c1);
        mesh.add_triangle(0, 1, 2);
        mesh.add_triangle(1, 2, 3);
        ui.painter().add(egui::Shape::mesh(mesh));
        rect.center().y + 120.0
    } else {
        rect.bottom() - 40.0
    };
    let text_w = if wide { (centre.x - scale * 0.3 - x).clamp(280.0, 440.0) } else { w.min(460.0) };
    let p = ui.painter();
    widgets::text(p, egui::pos2(x + 2.0, base - 176.0), egui::Align2::LEFT_BOTTOM, &hello().to_uppercase(), font(12.5, 700), Color32::from_white_alpha(150), 2.2);
    let big = if text_w < 380.0 { 54.0 } else { 66.0 };
    widgets::text(p, egui::pos2(x - 2.0, base - 104.0), egui::Align2::LEFT_BOTTOM, "Muse Wave", font(big, 800), TEXT, -big * 0.042);
    let words = if app.wave_loading { "Собираю волну…" } else { "Бесконечный поток по твоему вкусу: похожее на любимое и новое, без повторов" };
    let g = p.layout(words.to_string(), font(16.0, 400), DIM, text_w);
    p.galley(egui::pos2(x + 2.0, base - 96.0), g, DIM);
    let pc = egui::pos2(x + 34.0, base - 6.0);
    let playing_wave = app.player.wave && app.player.playing();
    let r = widgets::round_play(ui, "wave", pc, 66.0, playing_wave, app.wave_loading);
    let lbl = if playing_wave { "Волна играет" } else if app.player.wave && app.player.current().is_some() { "Продолжить волну" } else { "Слушать волну" };
    let p = ui.painter();
    widgets::text(p, egui::pos2(pc.x + 52.0, pc.y - 10.0), egui::Align2::LEFT_CENTER, lbl, font(16.5, 700), TEXT, -0.3);
    widgets::text(p, egui::pos2(pc.x + 52.0, pc.y + 12.0), egui::Align2::LEFT_CENTER, &format!("в любимом {} · в истории {}", app.lib.liked.len(), app.lib.history.len()), font(13.0, 400), DIM, 0.0);
    if r.clicked() {
        if app.player.wave && app.player.current().is_some() {
            app.player.toggle();
        } else {
            app.start_wave();
        }
    }
}

/// A plain drawing of a ringed planet for machines whose graphics card
/// cannot run the shader.
pub fn fallback_planet(ui: &Ui, c: egui::Pos2, r: f32) {
    let p = ui.painter();
    p.circle_filled(c, r, Color32::BLACK);
    for k in 0..14 {
        let y = -r + (k as f32 + 0.5) / 14.0 * 2.0 * r;
        let half = (r * r - y * y).max(0.0).sqrt();
        p.line_segment([c + Vec2::new(-half, y), c + Vec2::new(half, y)], Stroke::new(1.0 + (1.0 - k as f32 / 14.0) * 1.4, Color32::from_white_alpha(200)));
    }
    let pts: Vec<egui::Pos2> = (0..=90).map(|k| {
        let a = k as f32 / 90.0 * std::f32::consts::TAU;
        c + Vec2::new(a.cos() * r * 1.75, a.sin() * r * 0.42)
    }).collect();
    p.add(egui::Shape::line(pts, Stroke::new(1.2, Color32::from_white_alpha(180))));
}

fn home(app: &mut App, ui: &mut Ui) {
    egui::ScrollArea::vertical().id_salt("home").auto_shrink([false, false]).show(ui, |ui| {
        hero(app, ui);
        let since = app.page_since;
        let mut n = 0usize;
        let mut step = || {
            n += 1;
            n
        };
        if !app.lib.history.is_empty() {
            let f = widgets::fx(ui, since, step());
            widgets::appear(ui, f, |ui| {
                widgets::section(ui, "Недавно слушали");
                let list: Vec<Track> = app.lib.history.iter().take(14).cloned().collect();
                shelf(app, ui, &list, 172.0);
            });
        }
        if !app.lib.playlists.is_empty() {
            let f = widgets::fx(ui, since, step());
            widgets::appear(ui, f, |ui| {
                widgets::section(ui, "Твои плейлисты");
                let lists: Vec<(u64, String, Vec<Track>)> = app.lib.playlists.iter().take(14).map(|p| (p.id, p.title.clone(), p.tracks.clone())).collect();
                egui::ScrollArea::horizontal().id_salt("pls").show(ui, |ui| {
                    ui.horizontal(|ui| {
                        ui.spacing_mut().item_spacing.x = 14.0;
                        for (id, title, tracks) in lists {
                            let art = tracks.iter().find(|t| t.art.is_some()).and_then(|t| t.art.clone());
                            if widgets::card_art(ui, &mut app.images, art.as_deref(), id as i64, &title, &count(&tracks), 172.0, false).clicked() {
                                app.go(Page::Playlist(id));
                            }
                        }
                    });
                });
            });
        }
        let f = widgets::fx(ui, since, step());
        widgets::appear(ui, f, |ui| {
            widgets::section(ui, "Чарт SoundCloud");
            if app.trending.is_empty() {
                match app.trending_error.clone() {
                    Some(e) => {
                        ui.label(RichText::new(format!("Не загрузилось: {e}")).color(BAD));
                        if pill(ui, None, "Ещё раз", false).clicked() {
                            app.load_trending();
                        }
                    }
                    None => {
                        ui.add(egui::Spinner::new().size(22.0));
                    }
                }
            } else {
                chart(app, ui);
            }
        });
        let artists = artists(app);
        if artists.len() >= 3 {
            let f = widgets::fx(ui, since, step());
            widgets::appear(ui, f, |ui| {
                widgets::section(ui, "Артисты");
                egui::ScrollArea::horizontal().id_salt("artists").show(ui, |ui| {
                    ui.horizontal(|ui| {
                        ui.spacing_mut().item_spacing.x = 18.0;
                        for t in artists {
                            let name = t.lead().to_string();
                            let r = widgets::card_art(ui, &mut app.images, t.art.as_deref(), t.id, &name, "Артист", 128.0, true);
                            if r.clicked() {
                                match t.credits.iter().next() {
                                    Some((n, k)) => app.act(Act::Artist(n.clone(), k.clone())),
                                    None => {
                                        app.query = name.clone();
                                        app.go(Page::Search);
                                        app.search();
                                    }
                                }
                            }
                        }
                    });
                });
            });
        }
        if app.trending.len() > 10 {
            let f = widgets::fx(ui, since, step());
            widgets::appear(ui, f, |ui| {
                widgets::section(ui, "Ещё в тренде");
                let list = app.trending.clone();
                grid(app, ui, &list, 10, 168.0);
            });
        }
        ui.add_space(40.0);
    });
}

/// One artist per name, with a picture, from what is listened to and the
/// chart.
fn artists(app: &App) -> Vec<Track> {
    let mut seen = HashSet::new();
    let mut out = vec![];
    for t in app.lib.history.iter().chain(app.lib.liked.iter()).chain(app.trending.iter()) {
        let key = crate::names::spelling(t.lead());
        if key.is_empty() || t.art.is_none() || !seen.insert(key) {
            continue;
        }
        out.push(t.clone());
        if out.len() >= 14 {
            break;
        }
    }
    out
}

fn chart(app: &mut App, ui: &mut Ui) {
    let list: Vec<Track> = app.trending.iter().take(10).cloned().collect();
    let w = ui.available_width();
    let cols = if w > 800.0 { 2 } else { 1 };
    let cw = (w - 16.0 * (cols - 1) as f32) / cols as f32;
    let per = list.len().div_ceil(cols);
    let (liked, playlists) = row_ctx_data(app);
    let rcx = rc(app, ui, &liked, &playlists, None, false);
    let mut play = None;
    ui.horizontal_top(|ui| {
        ui.spacing_mut().item_spacing.x = 16.0;
        for c in 0..cols {
            ui.vertical(|ui| {
                ui.set_width(cw);
                ui.spacing_mut().item_spacing.y = 2.0;
                for i in c * per..((c + 1) * per).min(list.len()) {
                    let r = widgets::chart_row(ui, &mut app.images, &list[i], i + 1, cw, &rcx);
                    if r.clicked() {
                        play = Some(i);
                    }
                }
            });
        }
    });
    if let Some(i) = play {
        let all = app.trending.clone();
        app.player.play_list(all, i);
    }
}

fn local_offset() -> i64 {
    chrono::Local::now().offset().local_minus_utc() as i64
}

fn shelf(app: &mut App, ui: &mut Ui, list: &[Track], side: f32) {
    egui::ScrollArea::horizontal().id_salt(list.first().map(|t| t.id).unwrap_or(0)).show(ui, |ui| {
        ui.horizontal(|ui| {
            ui.spacing_mut().item_spacing.x = 14.0;
            for (i, t) in list.iter().enumerate() {
                let r = widgets::card(ui, &mut app.images, Some(t), &t.title, &t.artist, side);
                if r.clicked() {
                    app.player.play_list(list.to_vec(), i);
                }
                card_menu(app, &r, list, i);
            }
        });
    });
}

fn grid(app: &mut App, ui: &mut Ui, list: &[Track], skip: usize, side: f32) {
    let w = ui.available_width();
    let gap = 14.0;
    let per = ((w + gap) / (side + 8.0 + gap)).floor().max(1.0) as usize;
    // Stretch the cards a little so the grid fills the row instead of leaving a gap.
    let side = ((w + gap) / per as f32 - gap - 8.0).clamp(side, side * 1.4);
    let items: Vec<usize> = (skip..list.len()).collect();
    for chunk in items.chunks(per) {
        ui.horizontal(|ui| {
            ui.spacing_mut().item_spacing.x = gap;
            for &i in chunk {
                let t = &list[i];
                let r = widgets::card(ui, &mut app.images, Some(t), &t.title, &t.artist, side);
                if r.clicked() {
                    app.player.play_list(list.to_vec(), i);
                }
                card_menu(app, &r, list, i);
            }
        });
        ui.add_space(8.0);
    }
}

fn card_menu(app: &mut App, r: &egui::Response, list: &[Track], i: usize) {
    let mut out = None;
    let (liked, playlists) = row_ctx_data(app);
    let rc = RowCtx { liked: &liked, playing: None, playlists: &playlists, in_playlist: None, local: false, since: 0.0, time: 0.0, moving: false };
    r.context_menu(|ui| {
        let t = &list[i];
        if ui.button("Играть следующей").clicked() {
            out = Some(Act::PlayNext(t.clone()));
            ui.close();
        }
        if ui.button("В конец очереди").clicked() {
            out = Some(Act::Enqueue(vec![t.clone()]));
            ui.close();
        }
        if ui.button(if liked.contains(&t.id) { "Убрать из любимого" } else { "В любимое" }).clicked() {
            out = Some(Act::Like(t.clone()));
            ui.close();
        }
        widgets::add_menu(ui, std::slice::from_ref(t), &rc, &mut out);
        if ui.button("Радио по треку").clicked() {
            out = Some(Act::Radio(t.clone()));
            ui.close();
        }
    });
    if let Some(a) = out {
        app.act(a);
    }
}

/// Genres and moods to start from, as on the phone's search page.
const GENRES: [&str; 12] = ["Инди", "Поп", "Хип-хоп", "Электроника", "Эмбиент", "Рок", "Лоу-фай", "Фонк", "Джаз", "R&B", "Классика", "Для сна"];

fn search(app: &mut App, ui: &mut Ui) {
    widgets::page_title(ui, "Поиск", None);
    // The field: a glass pill with the magnifier.
    let w = ui.available_width().min(680.0);
    let (rect, _) = ui.allocate_exact_size(Vec2::new(w, 54.0), Sense::hover());
    let focused = ui.memory(|m| m.focused()) == Some(egui::Id::new("search-field"));
    let k = ui.ctx().animate_bool_with_time(egui::Id::new("search-focus"), focused, 0.2);
    let p = ui.painter();
    p.rect_filled(rect, CornerRadius::same(27), widgets::lerp_color(Color32::from_gray(17), Color32::from_gray(24), k));
    p.rect_stroke(rect, CornerRadius::same(27), Stroke::new(1.0, Color32::from_white_alpha(14 + (36.0 * k) as u8)), egui::StrokeKind::Inside);
    p.text(rect.left_center() + Vec2::new(28.0, 0.0), egui::Align2::CENTER_CENTER, ic::SEARCH.to_string(), icon_font(20.0, false), widgets::lerp_color(DIM, TEXT, k));
    let field = Rect::from_min_max(rect.min + Vec2::new(50.0, 0.0), rect.max - Vec2::new(20.0, 0.0));
    let edit = egui::TextEdit::singleline(&mut app.query)
        .id(egui::Id::new("search-field"))
        .hint_text(RichText::new("Песня, исполнитель или альбом").color(FAINT))
        .frame(egui::Frame::NONE)
        .desired_width(field.width())
        .font(font(17.0, 500))
        .vertical_align(Align::Center);
    let r = ui.put(field, edit);
    // Asked for a few frames in a row: the click that opened the page can
    // otherwise take the focus away again on release.
    if app.focus_search > 0 {
        r.request_focus();
        app.focus_search -= 1;
        ui.ctx().request_repaint();
    }
    if r.lost_focus() && ui.input(|i| i.key_pressed(egui::Key::Enter)) {
        app.search();
    }
    if r.changed() && app.query.trim().chars().count() >= 3 {
        // Typing pauses: search after a short wait.
        ui.ctx().request_repaint_after(Duration::from_millis(450));
        let now = ui.input(|i| i.time);
        ui.memory_mut(|m| m.data.insert_temp(egui::Id::new("typed"), now));
    }
    let typed: Option<f64> = ui.memory(|m| m.data.get_temp(egui::Id::new("typed")));
    if let Some(at) = typed {
        if ui.input(|i| i.time) - at > 0.45 {
            ui.memory_mut(|m| m.data.remove::<f64>(egui::Id::new("typed")));
            app.search_if_new();
        }
    }
    ui.add_space(14.0);
    ui.horizontal(|ui| {
        for (s, label) in [(SourcePick::All, "Везде"), (SourcePick::YouTube, "YouTube Music"), (SourcePick::SoundCloud, "SoundCloud")] {
            if s != SourcePick::All && !crate::sources::enabled(s.source()) { continue; }
            let on = app.source == s;
            if widgets::chip(ui, label, on).clicked() && !on {
                app.source = s;
                app.search_if_new();
            }
        }
        if app.searching {
            ui.add_space(8.0);
            ui.add(egui::Spinner::new().size(18.0));
        }
    });
    ui.add_space(16.0);
    if let Some(e) = &app.search_error {
        ui.label(RichText::new(format!("Поиск не удался: {e}")).color(BAD));
        return;
    }
    if app.results.is_empty() {
        if app.query.trim().is_empty() {
            genres(app, ui);
        } else if !app.searching {
            widgets::empty(ui, ic::SEARCH, "Ничего не нашлось", "Попробуй написать иначе или выбери другой сервис");
        }
        return;
    }
    let list = app.results.clone();
    let (liked, playlists) = row_ctx_data(app);
    let rc = rc(app, ui, &liked, &playlists, None, false);
    let mut out = None;
    widgets::track_table(ui, &mut app.images, &list, &rc, "results", &mut out);
    if let Some(a) = out {
        app.act(a);
    }
}

/// Big tiles of genres on the generated artwork; a click searches.
fn genres(app: &mut App, ui: &mut Ui) {
    ui.label(job("Жанры и настроения", font(23.0, 700), TEXT, -0.6));
    ui.add_space(12.0);
    let w = ui.available_width();
    let gap = 14.0;
    let per = ((w + gap) / (230.0 + gap)).floor().max(2.0) as usize;
    let tw = (w + gap) / per as f32 - gap;
    let th = 118.0;
    let mut pick = None;
    egui::ScrollArea::vertical().id_salt("genres").auto_shrink([false, false]).show(ui, |ui| {
        for (row, names) in GENRES.chunks(per).enumerate() {
            ui.horizontal(|ui| {
                ui.spacing_mut().item_spacing.x = gap;
                for (k, name) in names.iter().enumerate() {
                    let i = row * per + k;
                    let f = widgets::fx(ui, app.page_since, i);
                    widgets::appear(ui, f, |ui| {
                        let (r, resp) = ui.allocate_exact_size(Vec2::new(tw, th), Sense::click());
                        let s = widgets::press_scale(ui, &resp, 1.025, 0.97);
                        let shown = Rect::from_center_size(r.center(), r.size() * s);
                        let tex = app.images.generated_style(i % super::art::STYLES, 1000 + i as i64 * 37);
                        // The art fills the tile, cropped to its shape.
                        let uv = Rect::from_min_max(egui::pos2(0.0, 0.5 - th / tw * 0.5), egui::pos2(1.0, 0.5 + th / tw * 0.5));
                        egui::Image::new((tex.id(), shown.size())).uv(uv).corner_radius(CornerRadius::same(18)).paint_at(ui, shown);
                        let p = ui.painter();
                        let mut mesh = egui::Mesh::default();
                        let (c0, c1) = (Color32::from_black_alpha(230), Color32::from_black_alpha(40));
                        mesh.colored_vertex(shown.left_top(), c0);
                        mesh.colored_vertex(shown.right_top(), c1);
                        mesh.colored_vertex(shown.left_bottom(), c0);
                        mesh.colored_vertex(shown.right_bottom(), c1);
                        mesh.add_triangle(0, 1, 2);
                        mesh.add_triangle(1, 2, 3);
                        p.add(egui::Shape::mesh(mesh));
                        p.rect_stroke(shown, CornerRadius::same(18), Stroke::new(1.0, Color32::from_white_alpha(18)), egui::StrokeKind::Inside);
                        widgets::text(p, shown.left_bottom() + Vec2::new(18.0, -18.0), egui::Align2::LEFT_BOTTOM, name, font(23.0, 800), TEXT, -0.8);
                        if resp.on_hover_cursor(egui::CursorIcon::PointingHand).clicked() {
                            pick = Some(name.to_string());
                        }
                    });
                }
            });
            ui.add_space(gap);
        }
        ui.add_space(20.0);
    });
    if let Some(g) = pick {
        app.query = g;
        app.search();
    }
}

fn view(app: &mut App, ui: &mut Ui) {
    let Some(v) = app.view.as_ref() else {
        widgets::empty(ui, ic::USER, "Пусто", "");
        return;
    };
    let (title, loading, error, tracks, art) = (v.title.clone(), v.loading, v.error.clone(), v.tracks.clone(), v.art.clone());
    if loading {
        widgets::page_title(ui, &title, Some("Загружаю…"));
        ui.add(egui::Spinner::new());
        return;
    }
    if let Some(e) = error {
        widgets::page_title(ui, &title, None);
        ui.label(RichText::new(e).color(BAD));
        return;
    }
    let mut cover_track = tracks.first().cloned();
    if let (Some(t), Some(a)) = (cover_track.as_mut(), art) {
        t.art = Some(a);
    }
    let sub = count(&tracks);
    list_page_with_cover(app, ui, &title, &sub, tracks, cover_track);
}

fn list_page_with_cover(app: &mut App, ui: &mut Ui, title: &str, sub: &str, list: Vec<Track>, cover: Option<Track>) {
    let kind = if cover.as_ref().is_some_and(|c| c.release_id.is_some()) { "АЛЬБОМ" } else { "АРТИСТ" };
    let (play, shuffle) = header(app, ui, kind, title, sub, &list, cover.as_ref(), 21);
    if play {
        app.player.play_list(list.clone(), 0);
    }
    if shuffle {
        let mut l = list.clone();
        use rand::seq::SliceRandom;
        l.shuffle(&mut rand::rng());
        app.player.play_list(l, 0);
    }
    ui.horizontal(|ui| {
        if pill(ui, Some(ic::PLUS), "Сохранить как плейлист", false).clicked() {
            let id = app.lib.new_playlist(title, list.clone());
            app.toast("Плейлист сохранён");
            app.go(Page::Playlist(id));
        }
        if widgets::icon_button(ui, ic::EXPORT, 19.0, false, "Сохранить файлом .muse").clicked() {
            app.export(title, &list);
        }
    });
    ui.add_space(8.0);
    let (liked, playlists) = row_ctx_data(app);
    let rc = rc(app, ui, &liked, &playlists, None, false);
    let mut out = None;
    widgets::track_table(ui, &mut app.images, &list, &rc, title, &mut out);
    if let Some(a) = out {
        app.act(a);
    }
}

fn import(app: &mut App, ui: &mut Ui) {
    egui::ScrollArea::vertical().id_salt("import").auto_shrink([false, false]).show(ui, |ui| {
        widgets::page_title(ui, "Импорт", Some("Плейлисты из Яндекс Музыки, Spotify, файлов .muse с телефона и Dotify"));
        Frame::new().fill(Color32::from_gray(12)).stroke(Stroke::new(1.0, Color32::from_white_alpha(14))).corner_radius(CornerRadius::same(20)).inner_margin(Margin::same(22)).show(ui, |ui| {
            ui.set_width(ui.available_width().min(820.0));
            ui.label(job("По ссылке", font(18.0, 700), TEXT, -0.3));
            ui.label(RichText::new("Плейлист, альбом или трек. Можно вставить всё сообщение «Поделиться» целиком").color(DIM));
            ui.add_space(8.0);
            ui.horizontal(|ui| {
                let r = ui.add(egui::TextEdit::singleline(&mut app.import.link).hint_text("https://music.yandex.ru/…  или  https://open.spotify.com/…").desired_width(ui.available_width() - 130.0).margin(Margin::symmetric(12, 8)));
                let enter = r.lost_focus() && ui.input(|i| i.key_pressed(egui::Key::Enter));
                if pill(ui, None, "Открыть", true).clicked() || enter {
                    app.import_link();
                }
            });
            ui.add_space(12.0);
            ui.label(job("Из файла", font(18.0, 700), TEXT, -0.3));
            ui.label(RichText::new("«Поделиться → Отправить» в плейлисте на телефоне даёт файл .muse. Ещё подходит .dotifyplaylist. Файл можно просто перетащить в окно").color(DIM));
            ui.add_space(8.0);
            if pill(ui, Some(ic::FILE), "Выбрать файл", false).clicked() {
                if let Some(f) = rfd::FileDialog::new().add_filter("Плейлист", &["muse", "dotifyplaylist", "json"]).pick_file() {
                    app.open_paths(vec![f]);
                }
            }
        });
        ui.add_space(14.0);
        if app.import.opening {
            ui.horizontal(|ui| {
                ui.add(egui::Spinner::new());
                ui.label("Открываю…");
            });
        }
        if let Some(e) = &app.import.error {
            ui.label(RichText::new(e).color(BAD));
        }
        let Some(list) = app.import.list.clone() else { return };
        let total = app.import.found.len();
        let found = app.import.found.iter().filter(|f| matches!(f, Found::Yes(_))).count();
        let looking = app.import.found.iter().filter(|f| matches!(f, Found::Looking)).count();
        ui.label(job(&list.title, font(28.0, 800), TEXT, -0.8));
        ui.label(RichText::new(format!("{} · {} · нашлось {found}{}", list.from, songs(total), if looking > 0 { format!(", ищу ещё {looking}") } else { String::new() })).color(DIM));
        ui.add_space(8.0);
        // Where to.
        ui.horizontal_wrapped(|ui| {
            ui.label("Куда добавить:");
            ui.radio_value(&mut app.import.target, ImportTarget::New, "Новый плейлист");
            ui.radio_value(&mut app.import.target, ImportTarget::Liked, "Любимое");
            let lists: Vec<(u64, String)> = app.lib.playlists.iter().map(|p| (p.id, p.title.clone())).collect();
            if !lists.is_empty() {
                let label = match app.import.target {
                    ImportTarget::Existing(id) => lists.iter().find(|l| l.0 == id).map(|l| l.1.clone()).unwrap_or_default(),
                    _ => "в плейлист…".into(),
                };
                egui::ComboBox::from_id_salt("into").selected_text(label).show_ui(ui, |ui| {
                    for (id, name) in &lists {
                        ui.selectable_value(&mut app.import.target, ImportTarget::Existing(*id), name);
                    }
                });
            }
        });
        if app.import.target == ImportTarget::New {
            ui.horizontal(|ui| {
                ui.label("Название:");
                ui.add(egui::TextEdit::singleline(&mut app.import.name).desired_width(320.0));
            });
        }
        ui.add_space(6.0);
        let chosen = app.import.found.iter().enumerate().filter(|(i, f)| matches!(f, Found::Yes(_)) && !app.import.skip.contains(i)).count();
        if pill(ui, Some(ic::CHECK), &format!("Добавить {chosen}"), true).clicked() {
            app.import_commit();
            return;
        }
        ui.add_space(10.0);
        for (i, row) in list.rows.iter().enumerate() {
            let state = &app.import.found[i];
            let skipped = app.import.skip.contains(&i);
            let (rect, resp) = ui.allocate_exact_size(Vec2::new(ui.available_width().min(900.0), 48.0), Sense::click());
            // Hundreds of rows: only the ones on screen are drawn.
            if !ui.is_rect_visible(rect) {
                continue;
            }
            if resp.hovered() {
                ui.painter().rect_filled(rect, CornerRadius::same(8), HOVER);
            }
            let probe = match state {
                Found::Yes(t) => t.clone(),
                _ => row.probe(),
            };
            let c = Rect::from_min_size(rect.min + Vec2::new(8.0, 6.0), Vec2::splat(36.0));
            widgets::paint_cover(ui, &mut app.images, Some(&probe), c, 6, false);
            let dim = matches!(state, Found::No) || skipped;
            let p = ui.painter();
            let tf = FontId::proportional(14.0);
            let sf = FontId::proportional(12.0);
            p.text(c.right_center() + Vec2::new(12.0, -8.0), egui::Align2::LEFT_CENTER, widgets::elide(ui, &row.title, &tf, rect.width() * 0.55), tf, if dim { FAINT } else { TEXT });
            p.text(c.right_center() + Vec2::new(12.0, 9.0), egui::Align2::LEFT_CENTER, widgets::elide(ui, &row.artist, &sf, rect.width() * 0.55), sf.clone(), if dim { FAINT } else { DIM });
            let status = match state {
                Found::Looking => "ищу…".to_string(),
                Found::No => "не нашлось".to_string(),
                Found::Yes(t) if skipped => format!("снято · {}", t.source()),
                Found::Yes(t) => format!("{} · {}", t.source(), t.length()),
            };
            p.text(rect.right_center() - Vec2::new(12.0, 0.0), egui::Align2::RIGHT_CENTER, status, sf, if matches!(state, Found::No) { BAD } else { DIM });
            if resp.clicked() && matches!(state, Found::Yes(_)) {
                if skipped {
                    app.import.skip.remove(&i);
                } else {
                    app.import.skip.insert(i);
                }
            }
            if resp.double_clicked() {
                if let Found::Yes(t) = state {
                    let t = t.clone();
                    app.player.play_list(vec![t], 0);
                }
            }
        }
        ui.add_space(30.0);
    });
}

fn settings(app: &mut App, ui: &mut Ui) {
    egui::ScrollArea::vertical().id_salt("settings").auto_shrink([false, false]).show(ui, |ui| {
        widgets::page_title(ui, "Настройки", None);
        let card = |ui: &mut Ui, title: &str, add: &mut dyn FnMut(&mut Ui)| {
            Frame::new().fill(Color32::from_gray(12)).stroke(Stroke::new(1.0, Color32::from_white_alpha(14))).corner_radius(CornerRadius::same(20)).inner_margin(Margin::same(22)).show(ui, |ui| {
                ui.set_width(ui.available_width().min(820.0));
                ui.label(job(title, font(18.0, 700), TEXT, -0.3));
                ui.add_space(10.0);
                add(ui);
            });
            ui.add_space(12.0);
        };
        card(ui, "Источники", &mut |ui| {
            ui.horizontal_wrapped(|ui| {
                for (s, other) in [(SourcePick::YouTube, SourcePick::SoundCloud), (SourcePick::SoundCloud, SourcePick::YouTube)] {
                    let only = app.settings.enabled_sources == s;
                    let on = app.settings.enabled_sources != other;
                    ui.add_enabled_ui(!only, |ui| {
                        if widgets::chip(ui, s.source().label(), on).clicked() {
                            let next = if on { other } else { SourcePick::All };
                            app.settings.enabled_sources = next;
                            crate::sources::set_enabled(next.source());
                            app.source = SourcePick::All;
                            app.settings.source = app.source;
                            app.results.clear();
                            app.search();
                        }
                    });
                }
            });
            ui.label(RichText::new("Оставьте включённым хотя бы один источник звука").color(DIM));
        });
        card(ui, "Звук", &mut |ui| {
            ui.horizontal(|ui| {
                ui.label("Куда выводить:");
                let current = app.settings.device.clone().unwrap_or_else(|| "Как в системе".into());
                egui::ComboBox::from_id_salt("dev").width(360.0).selected_text(current).show_ui(ui, |ui| {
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
                });
                if ui.button("Обновить список").clicked() {
                    app.devices = crate::audio::engine::devices();
                }
            });
            let name = app.player.engine.shared.device_name.lock().unwrap().clone();
            if !name.is_empty() {
                ui.label(RichText::new(format!("Сейчас: {name}")).color(DIM));
            }
            if let Some(e) = app.player.engine.shared.device_error.lock().unwrap().clone() {
                ui.label(RichText::new(e).color(BAD));
            }
            ui.add_space(6.0);
            ui.label(RichText::new("Эквалайзер — кнопка с ползунками справа внизу. На компьютере он работает со всеми сервисами: звук Muse обрабатывает сама").color(DIM));
        });
        card(ui, "Планета", &mut |ui| {
            ui.label(RichText::new("Она живёт на главной и, если выбрать, за обложкой в плеере. Тяни мышью — повернётся, щёлкни — пойдёт волна").color(DIM));
            ui.add_space(10.0);
            let failed = app.planet.failed();
            ui.horizontal_wrapped(|ui| {
                ui.spacing_mut().item_spacing = Vec2::new(10.0, 10.0);
                for (i, name) in planet::MODELS.iter().enumerate() {
                    let (rect, resp) = ui.allocate_exact_size(Vec2::new(104.0, 128.0), Sense::click());
                    let on = app.settings.planet == i;
                    let h = ui.ctx().animate_bool_with_time(resp.id.with("h"), resp.hovered(), 0.15);
                    ui.painter().rect_filled(rect, CornerRadius::same(16), Color32::from_gray(6 + (8.0 * h) as u8));
                    let canvas = Rect::from_min_size(rect.min + Vec2::new(4.0, 4.0), Vec2::new(96.0, 96.0));
                    if failed {
                        fallback_planet(ui, canvas.center(), 18.0);
                    } else {
                        let key: &'static str = ["m0", "m1", "m2", "m3", "m4", "m5", "m6"][i];
                        let mut motion = app.orbs.remove(key).unwrap_or_default();
                        planet::show(ui, &app.planet, &mut motion, canvas, planet::Look { model: i, lively: on, interactive: false, ..Default::default() });
                        app.orbs.insert(key, motion);
                    }
                    if on {
                        ui.painter().rect_stroke(rect, CornerRadius::same(16), Stroke::new(1.5, accent_color()), egui::StrokeKind::Inside);
                    }
                    ui.painter().text(egui::pos2(rect.center().x, rect.bottom() - 16.0), egui::Align2::CENTER_CENTER, *name, font(12.5, if on { 700 } else { 500 }), if on { TEXT } else { DIM });
                    if resp.on_hover_cursor(egui::CursorIcon::PointingHand).clicked() {
                        app.settings.planet = i;
                    }
                }
            });
            ui.add_space(12.0);
            ui.label(RichText::new("Фон большого плеера").color(DIM));
            ui.add_space(6.0);
            ui.horizontal(|ui| {
                for (b, label) in [(Backdrop::Glow, "Свечение обложки"), (Backdrop::Planet, "Планета"), (Backdrop::Plain, "Чёрный")] {
                    if widgets::chip(ui, label, app.settings.backdrop == b).clicked() {
                        app.settings.backdrop = b;
                    }
                }
            });
            if failed {
                ui.add_space(6.0);
                ui.label(RichText::new("Видеокарта не запустила шейдер планеты, поэтому она нарисована попроще").color(FAINT));
            }
        });
        card(ui, "Оформление", &mut |ui| {
            ui.label("Акцент — цвет кнопки «Слушать», прогресса и выбранного:");
            ui.add_space(6.0);
            ui.horizontal_wrapped(|ui| {
                for (name, rgb) in ACCENTS {
                    let c = Color32::from_rgb((rgb >> 16) as u8, (rgb >> 8) as u8, rgb as u8);
                    let (rect, resp) = ui.allocate_exact_size(Vec2::new(96.0, 64.0), Sense::click());
                    let on = app.settings.accent == rgb;
                    ui.painter().rect_filled(rect, CornerRadius::same(10), if resp.hovered() { HOVER2 } else { Color32::from_rgb(14, 14, 17) });
                    if on {
                        ui.painter().rect_stroke(rect, CornerRadius::same(10), Stroke::new(1.5, c), egui::StrokeKind::Inside);
                    }
                    ui.painter().circle_filled(rect.center_top() + Vec2::new(0.0, 22.0), 11.0, c);
                    ui.painter().text(rect.center_bottom() - Vec2::new(0.0, 14.0), egui::Align2::CENTER_CENTER, name, FontId::proportional(12.0), if on { TEXT } else { DIM });
                    if resp.clicked() {
                        app.settings.accent = rgb;
                        set_accent(rgb);
                    }
                }
            });
            ui.add_space(8.0);
            ui.horizontal(|ui| {
                ui.label("Размер текста песен:");
                ui.spacing_mut().slider_width = 220.0;
                ui.add(egui::Slider::new(&mut app.settings.lyrics_size, 16.0..=34.0).step_by(1.0));
            });
        });
        card(ui, "Горячие клавиши", &mut |ui| {
            for (k, v) in [
                ("Пробел", "пауза и снова"),
                ("Ctrl + → / ←", "следующая / предыдущая"),
                ("Shift + → / ←", "на 10 секунд вперёд / назад"),
                ("Ctrl + ↑ / ↓", "громкость"),
                ("Ctrl + F", "поиск"),
                ("Ctrl + L", "в любимое"),
                ("Ctrl + S / Ctrl + R", "вперемешку / повтор"),
                ("Ctrl + T / Ctrl + Q", "текст / очередь"),
                ("Esc", "назад"),
            ] {
                ui.horizontal(|ui| {
                    ui.add_sized([190.0, 20.0], egui::Label::new(RichText::new(k).font(font(14.0, 600))));
                    ui.label(RichText::new(v).color(DIM));
                });
            }
        });
        card(ui, "Данные", &mut |ui| {
            let dir = crate::store::dir();
            ui.label(RichText::new(format!("Медиатека и настройки лежат в {}", dir.display())).color(DIM));
            ui.horizontal(|ui| {
                if ui.button("Открыть папку").clicked() {
                    let _ = open::that(&dir);
                }
                if ui.button("Сохранить «Любимое» файлом .muse").clicked() {
                    let l = app.lib.liked.clone();
                    app.export("Любимое", &l);
                }
            });
            ui.label(RichText::new("С телефона любимое переносится так: «Любимое» → «Поделиться» → «Отправить», файл .muse — в «Импорт» здесь").color(DIM));
        });
        card(ui, "О приложении", &mut |ui| {
            ui.label(format!("Muse для компьютера {}", env!("CARGO_PKG_VERSION")));
            ui.label(RichText::new("Музыка из YouTube Music и SoundCloud, тексты из LRCLIB, импорт из Яндекс Музыки, Spotify и Dotify. Шрифт Onest (OFL), значки Phosphor (MIT)").color(DIM));
            ui.add_space(6.0);
            if ui.link("Comaru | Code — t.me/comarulovecode").clicked() {
                let _ = open::that("https://t.me/comarulovecode");
            }
        });
    });
}

/// The big «now playing» page, as on the phone: the cover breathing inside a
/// ring of dots, the room washed in its colour (or the planet behind it), the
/// title in bold, a wide scrubber and a big white play button. The words or
/// what comes next take the right side.
fn playing(app: &mut App, ui: &mut Ui) {
    let Some(t) = app.player.current().cloned() else {
        ui.add_space(80.0);
        widgets::empty(ui, ic::VINYL, "Ничего не играет", "Включи что-нибудь — или волну на главной");
        return;
    };
    app.want_lyrics(&t);
    let m = ui.max_rect();
    let room = Rect::from_min_max(egui::pos2(m.left() - 32.0, m.top()), egui::pos2(m.right() + 26.0, m.bottom()));
    let now = ui.input(|i| i.time);
    let playing = app.player.playing();
    let glow = app.glow();
    let wordless = matches!(app.lyrics.get(&t.id), Some(LyricsState::Ready(Lyrics::None | Lyrics::Instrumental)) | Some(LyricsState::Failed(_)));
    // The words come in from the right and the cover moves over for them.
    let wide = m.width() > 820.0;
    let full_w = (m.width() * 0.44).min(580.0);
    let stage = ui.ctx().animate_bool_with_time_and_easing(egui::Id::new("np-stage"), wide && app.settings.np_lyrics, 0.5, egui::emath::easing::cubic_in_out);
    let right_w = full_w * stage;
    let left = Rect::from_min_max(m.min + Vec2::new(0.0, 64.0), egui::pos2(m.right() - right_w - 30.0 * stage, m.bottom() - 18.0));
    // The cover in its ring.
    let below = 238.0;
    let side = (left.height() - below).min(left.width() * 0.8).clamp(200.0, 620.0);
    let ring_c = egui::pos2(left.center().x, left.top() + side / 2.0 + 4.0);
    // The backdrop.
    match app.settings.backdrop {
        Backdrop::Glow => {
            let p = ui.painter().with_clip_rect(room);
            let tt = now as f32;
            for (k, (sx, sy, sp, r)) in [(0.28f32, 0.35f32, 0.11f32, 0.75f32), (0.72, 0.62, 0.08, 0.62), (0.5, 0.15, 0.06, 0.5)].iter().enumerate() {
                let c = room.left_top() + Vec2::new(room.width() * (sx + 0.07 * (tt * sp + k as f32).sin()), room.height() * (sy + 0.06 * (tt * sp * 1.3 + k as f32 * 2.0).cos()));
                let col = if k == 2 { glow.gamma_multiply(0.35) } else { glow.gamma_multiply(0.55) };
                widgets::radial(&p, c, room.height().max(room.width() * 0.5) * r, col);
            }
            widgets::vgradient(&p, Rect::from_min_max(egui::pos2(room.left(), room.bottom() - 220.0), room.max), Color32::TRANSPARENT, Color32::from_black_alpha(200));
            ui.ctx().request_repaint_after(Duration::from_millis(33));
        }
        Backdrop::Planet if !app.planet.failed() => {
            let mut motion = app.orbs.remove("playing").unwrap_or_default();
            let scale = side * 1.5;
            planet::show(ui, &app.planet, &mut motion, room, planet::Look { model: app.settings.planet, lively: playing, tint: Color32::WHITE, alpha: 0.6, scale: Some(scale), shift: ring_c - room.center(), edge: 0.05, interactive: false, ..Default::default() });
            app.orbs.insert("playing", motion);
            widgets::vgradient(ui.painter(), Rect::from_min_max(room.min, egui::pos2(room.right(), room.top() + 300.0)), glow.gamma_multiply(0.3), Color32::TRANSPARENT);
        }
        _ => {
            widgets::vgradient(ui.painter(), Rect::from_min_max(room.min, egui::pos2(room.right(), room.top() + room.height() * 0.7)), glow.gamma_multiply(0.4), Color32::TRANSPARENT);
        }
    }

    // Header.
    let p = ui.painter();
    widgets::text(p, egui::pos2(left.center().x, m.top() + 32.0), egui::Align2::CENTER_CENTER, "СЕЙЧАС ИГРАЕТ", font(12.0, 700), Color32::from_white_alpha(170), 2.4);
    let from = match (&app.player.format, app.player.wave) {
        (Some(f), true) => format!("Muse Wave · {} · {f}", app.player.provider),
        (Some(f), false) => format!("{} · {f}", app.player.provider),
        (None, true) => format!("Muse Wave · {}", app.player.provider),
        (None, false) => app.player.provider.clone(),
    };
    p.text(egui::pos2(left.center().x, m.top() + 50.0), egui::Align2::CENTER_CENTER, from, font(11.5, 500), FAINT);

    let card = side * 0.8;
    let breathe = ui.ctx().animate_value_with_time(egui::Id::new("np-breathe"), if playing { 1.0 } else { 0.0 }, 0.6);
    // Eased with a little overshoot, as the phone's easeOutBack.
    let k = widgets::ease_out_back(breathe);
    let scale = 0.9 + 0.1 * k;
    let tt = now as f32;
    let sway = if playing { Vec2::new((tt * 0.45).sin() * 4.0, (tt * 0.7).cos() * 3.0) } else { Vec2::ZERO };
    // Ring of 120 dots, a wave running round it while it plays.
    let drift = (now / 28.0).fract() as f32;
    let r = side / 2.0 - 4.0;
    let a = accent_color();
    let p = ui.painter();
    for i in 0..120 {
        let ang = i as f32 / 120.0 * std::f32::consts::TAU + drift * std::f32::consts::TAU;
        let wave = if playing { (ang * 3.0 - drift * std::f32::consts::TAU * 14.0).sin() * 0.5 + 0.5 } else { 0.0 };
        let rad = (0.9 + 0.8 * wave + if playing { 0.0 } else { -0.2 }) * 1.25;
        p.circle_filled(ring_c + Vec2::angled(ang) * r, rad, if a == Color32::WHITE { Color32::from_white_alpha(230) } else { a });
    }
    let art_rect = Rect::from_center_size(ring_c + sway, Vec2::splat(card * scale));
    let sh = egui::Shadow { offset: [0, 24], blur: 60, spread: 0, color: Color32::from_black_alpha(210) };
    p.add(sh.as_shape(art_rect, CornerRadius::same(22)));
    let art = t.art.clone();
    let tex = art.as_deref().and_then(|u| app.images.get(u, super::images::Size::Big)).unwrap_or_else(|| app.images.generated(t.id));
    egui::Image::new((tex.id(), art_rect.size())).corner_radius(CornerRadius::same(22)).paint_at(ui, art_rect);
    ui.painter().rect_stroke(art_rect, CornerRadius::same(22), Stroke::new(1.0, Color32::from_white_alpha(20)), egui::StrokeKind::Inside);
    if playing {
        ui.ctx().request_repaint();
    }

    // Title, artist, heart.
    let mut y = ring_c.y + side / 2.0 + 18.0;
    let tw = (left.width() * 0.86).min(620.0);
    let x0 = left.center().x - tw / 2.0;
    let p = ui.painter();
    let tf = font(30.0, 800);
    p.text(egui::pos2(x0, y + 16.0), egui::Align2::LEFT_CENTER, widgets::elide(ui, &t.title, &tf, tw - 50.0), tf, TEXT);
    let af = font(16.5, 400);
    let artist_r = p.text(egui::pos2(x0, y + 46.0), egui::Align2::LEFT_CENTER, widgets::elide(ui, &t.artist, &af, tw - 50.0), af, DIM);
    if let Some((name, key)) = t.credits.iter().next() {
        let ar = ui.interact(artist_r, ui.id().with("np-artist"), Sense::click()).on_hover_cursor(egui::CursorIcon::PointingHand);
        if ar.clicked() {
            app.act(Act::Artist(name.clone(), key.clone()));
        }
    }
    let liked = app.lib.is_liked(&t);
    let hr = Rect::from_center_size(egui::pos2(x0 + tw - 18.0, y + 28.0), Vec2::splat(44.0));
    let hresp = ui.interact(hr, ui.id().with("np-heart"), Sense::click()).on_hover_text("В любимое (Ctrl+L)");
    let hk = widgets::press_scale(ui, &hresp, 1.12, 0.8);
    let pop = ui.ctx().animate_bool_with_time_and_easing(egui::Id::new(("np-like", t.id)), liked, 0.4, widgets::ease_out_back);
    ui.painter().text(hr.center(), egui::Align2::CENTER_CENTER, ic::HEART.to_string(), icon_font(27.0 * hk * (0.85 + 0.15 * pop), liked), if liked { a } else { TEXT });
    if hresp.clicked() {
        app.act(Act::Like(t.clone()));
    }
    y += 76.0;

    // Scrubber.
    let len = app.player.length();
    let pos = app.player.position().min(if len > 0.0 { len } else { f64::MAX });
    let bar = Rect::from_min_size(egui::pos2(x0, y), Vec2::new(tw, 22.0));
    let bresp = ui.interact(bar, ui.id().with("np-seek"), Sense::click_and_drag());
    let frac_of = |x: f32| ((x - bar.left()) / bar.width()).clamp(0.0, 1.0);
    let dragging = bresp.interact_pointer_pos().filter(|_| bresp.dragged() || bresp.is_pointer_button_down_on()).map(|pp| frac_of(pp.x));
    let shown = dragging.unwrap_or(if len > 0.0 { (pos / len) as f32 } else { 0.0 });
    let hot = ui.ctx().animate_bool_with_time(bresp.id.with("hot"), bresp.hovered() || dragging.is_some(), 0.15);
    let th = 4.0 + 2.0 * hot;
    let line = Rect::from_center_size(bar.center(), Vec2::new(bar.width(), th));
    let p = ui.painter();
    p.rect_filled(line, CornerRadius::same(3), Color32::from_white_alpha(40));
    let filled = Rect::from_min_max(line.min, egui::pos2(line.left() + line.width() * shown, line.bottom()));
    p.rect_filled(filled, CornerRadius::same(3), if a == Color32::WHITE { TEXT } else { a });
    p.circle_filled(egui::pos2(filled.right(), line.center().y), 5.0 + 3.0 * hot, TEXT);
    let shown_pos = if let Some(fr) = dragging { fr as f64 * len } else { pos };
    p.text(egui::pos2(bar.left(), bar.bottom() + 12.0), egui::Align2::LEFT_CENTER, time(shown_pos), font(12.5, 500), DIM);
    p.text(egui::pos2(bar.right(), bar.bottom() + 12.0), egui::Align2::RIGHT_CENTER, if len > 0.0 { format!("−{}", time((len - shown_pos).max(0.0))) } else { "—".into() }, font(12.5, 500), DIM);
    if (bresp.drag_stopped() || bresp.clicked()) && len > 0.0 {
        if let Some(pp) = bresp.interact_pointer_pos() {
            app.player.seek(frac_of(pp.x) as f64 * len);
        }
    }
    bresp.on_hover_cursor(egui::CursorIcon::PointingHand);
    y += 74.0;

    // Controls.
    let cx = left.center().x;
    let busy = matches!(app.player.state, crate::player::State::Finding | crate::player::State::Loading) || (app.player.engine.buffering() && playing);
    if widgets::round_play(ui, "np", egui::pos2(cx, y), 72.0, playing, busy).on_hover_text("Пауза (Пробел)").clicked() {
        app.player.toggle();
    }
    let btn = |ui: &mut Ui, x: f32, c: char, size: f32, on: bool, fill: bool, tip: &str| -> bool {
        let r = Rect::from_center_size(egui::pos2(x, y), Vec2::splat(size + 22.0));
        let resp = ui.interact(r, ui.id().with(("np-btn", c as u32)), Sense::click()).on_hover_text(tip).on_hover_cursor(egui::CursorIcon::PointingHand);
        widgets::paint_icon_button(ui, &resp, r, c, size, on, fill);
        if on {
            ui.painter().circle_filled(r.center() + Vec2::new(0.0, size * 0.85), 2.2, accent_color());
        }
        resp.clicked()
    };
    if btn(ui, cx - 86.0, ic::PREV, 30.0, false, true, "Предыдущая (Ctrl+←)") {
        app.player.previous();
    }
    if btn(ui, cx + 86.0, ic::NEXT, 30.0, false, true, "Следующая (Ctrl+→)") {
        app.player.next();
    }
    let sh_on = app.player.shuffle;
    if btn(ui, cx - 170.0, ic::SHUFFLE, 21.0, sh_on, false, "Вперемешку (Ctrl+S)") {
        app.player.set_shuffle(!sh_on);
    }
    let (rc_icon, rtip) = match app.player.repeat {
        crate::player::Repeat::Off => (ic::REPEAT, "Повтор выключен (Ctrl+R)"),
        crate::player::Repeat::All => (ic::REPEAT, "Повтор очереди (Ctrl+R)"),
        crate::player::Repeat::One => (ic::REPEAT_ONE, "Повтор песни (Ctrl+R)"),
    };
    if btn(ui, cx + 170.0, rc_icon, 21.0, app.player.repeat != crate::player::Repeat::Off, false, rtip) {
        app.player.cycle_repeat();
    }
    // The sleep timer, since the bar is away here, and the words.
    {
        let r = Rect::from_center_size(egui::pos2(cx - 250.0, y), Vec2::splat(40.0));
        let on = app.player.sleep != crate::player::Sleep::Off;
        let resp = ui.interact(r, ui.id().with("np-sleep"), Sense::click()).on_hover_text(super::bar::sleep_tip(app)).on_hover_cursor(egui::CursorIcon::PointingHand);
        widgets::paint_icon_button(ui, &resp, r, ic::MOON, 20.0, on, on);
        if on {
            ui.painter().circle_filled(r.center() + Vec2::new(0.0, 17.0), 2.2, accent_color());
        }
        widgets::glass_popup(&resp, 330.0, |ui| super::bar::sleep_menu(app, ui));
    }
    if wide && btn(ui, cx + 250.0, ic::LYRICS, 20.0, app.settings.np_lyrics, false, if app.settings.np_lyrics { "Спрятать текст (Ctrl+T)" } else { "Показать текст (Ctrl+T)" }) {
        app.settings.np_lyrics = !app.settings.np_lyrics;
    }
    if let crate::player::State::Failed(e) = &app.player.state {
        let e = format!("Не играет: {e} — нажми, чтобы ещё раз");
        let rr = ui.painter().text(egui::pos2(cx, y + 54.0), egui::Align2::CENTER_CENTER, widgets::elide(ui, &e, &font(12.5, 500), tw), font(12.5, 500), BAD);
        if ui.interact(rr, ui.id().with("np-retry"), Sense::click()).clicked() {
            app.player.retry();
        }
    }

    // The right side: the words, or what comes next.
    if stage > 0.01 {
        let rr = Rect::from_min_max(egui::pos2(m.right() - full_w, m.top() + 70.0), egui::pos2(m.right(), m.bottom() - 20.0));
        let mut child = ui.new_child(egui::UiBuilder::new().max_rect(rr).layout(Layout::top_down(Align::Min)));
        child.set_clip_rect(Rect::from_min_max(egui::pos2(m.right() - right_w - 20.0, room.top()), room.max));
        widgets::slide(&mut child, stage, Vec2::new((1.0 - stage) * 120.0, 0.0), |ui| {
            if wordless {
                up_next(app, ui);
            } else {
                lyrics_view(app, ui, &t, app.settings.lyrics_size + 8.0, "big-lyrics");
            }
        });
        if stage < 1.0 {
            ui.ctx().request_repaint();
        }
    }
}

fn up_next(app: &mut App, ui: &mut Ui) {
    let state = app.lyrics.get(&app.player.current().map(|t| t.id).unwrap_or(0)).cloned();
    let note = match state {
        Some(LyricsState::Ready(Lyrics::Instrumental)) => "Без слов — это инструментал",
        Some(LyricsState::Failed(_)) => "Текст не загрузился",
        _ => "Текста этой песни нет на LRCLIB",
    };
    ui.add_space(10.0);
    ui.label(RichText::new(note).size(13.0).color(FAINT));
    ui.add_space(18.0);
    ui.label(job("Дальше", font(26.0, 800), TEXT, -0.8));
    ui.add_space(8.0);
    let start = app.player.index.map(|i| i + 1).unwrap_or(0);
    let next: Vec<(usize, Track)> = app.player.queue.iter().cloned().enumerate().skip(start).take(10).collect();
    if next.is_empty() {
        ui.label(RichText::new(if app.player.wave { "Волна подберёт ещё" } else { "Очередь закончится на этой песне" }).color(DIM));
        return;
    }
    let mut jump = None;
    for (i, t) in next {
        let (rect, r) = ui.allocate_exact_size(Vec2::new(ui.available_width().min(520.0), 56.0), Sense::click());
        if r.hovered() {
            ui.painter().rect_filled(rect, CornerRadius::same(10), HOVER);
        }
        let c = egui::Rect::from_min_size(rect.min + Vec2::new(8.0, 8.0), Vec2::splat(40.0));
        widgets::paint_cover(ui, &mut app.images, Some(&t), c, 6, false);
        let x = c.right() + 12.0;
        let w = rect.right() - x - 10.0;
        ui.painter().text(egui::pos2(x, rect.top() + 18.0), egui::Align2::LEFT_CENTER, widgets::elide(ui, &t.title, &FontId::proportional(15.0), w), FontId::proportional(15.0), TEXT);
        ui.painter().text(egui::pos2(x, rect.top() + 38.0), egui::Align2::LEFT_CENTER, widgets::elide(ui, &t.artist, &FontId::proportional(13.0), w), FontId::proportional(13.0), DIM);
        if r.on_hover_text("Двойной клик — играть").double_clicked() {
            jump = Some(i);
        }
    }
    if let Some(i) = jump {
        app.player.jump(i);
    }
}

pub fn lyrics_view(app: &mut App, ui: &mut Ui, t: &Track, size: f32, id: &str) {
    let state = app.lyrics.get(&t.id).cloned();
    match state {
        None | Some(LyricsState::Loading) => {
            ui.add_space(30.0);
            ui.horizontal(|ui| {
                ui.add(egui::Spinner::new());
                ui.label(RichText::new("Ищу текст…").color(DIM));
            });
        }
        Some(LyricsState::Failed(e)) => {
            ui.label(RichText::new(format!("Текст не загрузился: {e}")).color(DIM));
            if ui.button("Ещё раз").clicked() {
                app.lyrics.remove(&t.id);
            }
        }
        Some(LyricsState::Ready(Lyrics::None)) => {
            widgets::empty(ui, ic::LYRICS, "Текста нет", "LRCLIB не знает эту песню");
        }
        Some(LyricsState::Ready(Lyrics::Instrumental)) => {
            widgets::empty(ui, ic::NOTES, "Без слов", "Это инструментал");
        }
        Some(LyricsState::Ready(Lyrics::Plain(text))) => {
            egui::ScrollArea::vertical().id_salt(id).auto_shrink([false, false]).show(ui, |ui| {
                ui.add_space(10.0);
                ui.label(RichText::new(text).size(size * 0.8).color(TEXT));
                ui.add_space(40.0);
            });
        }
        Some(LyricsState::Ready(Lyrics::Synced(lines))) => {
            let pos = app.player.position() + 0.25;
            let cur = lyrics::current(&lines, pos);
            let mut seek = None;
            let manual = app.lyrics_scrolled.is_some_and(|at| at.elapsed() < Duration::from_secs(4));
            // When these words first showed, for them to come in line by line.
            let now = ui.input(|i| i.time);
            let since = ui.data_mut(|d| *d.get_temp_mut_or_insert_with(egui::Id::new(("lyr-since", id, t.id)), || now));
            let first = cur.unwrap_or(0).saturating_sub(3);
            let out = egui::ScrollArea::vertical().id_salt(id).auto_shrink([false, false]).show(ui, |ui| {
                ui.add_space(ui.available_height() * 0.3);
                for (i, l) in lines.iter().enumerate() {
                    let text = if l.text.is_empty() { "♪".to_string() } else { l.text.clone() };
                    let on = Some(i) == cur;
                    let past = cur.is_some_and(|c| i < c);
                    let k = ui.ctx().animate_bool_with_time_and_easing(egui::Id::new(("lyr-on", id, t.id, i)), on, 0.42, egui::emath::easing::cubic_out);
                    let base = if past { Color32::from_white_alpha(70) } else { Color32::from_white_alpha(95) };
                    let col = widgets::lerp_color(base, TEXT, k);
                    let o = ui.cursor().min;
                    let grow = egui::emath::TSTransform::from_translation(o.to_vec2() + Vec2::new(8.0 * k, 0.0)) * egui::emath::TSTransform::from_scaling(1.0 + 0.045 * k) * egui::emath::TSTransform::from_translation(-o.to_vec2());
                    let fx = widgets::fx(ui, since, i.saturating_sub(first));
                    let r = widgets::appear(ui, fx, |ui| {
                        ui.with_visual_transform(grow, |ui| ui.add(egui::Label::new(RichText::new(text).font(font(size, if k > 0.5 { 800 } else { 700 })).color(col)).sense(Sense::click()).wrap())).inner
                    });
                    let r = r.on_hover_cursor(egui::CursorIcon::PointingHand);
                    if r.clicked() {
                        seek = Some(l.at);
                    }
                    if on && !manual {
                        r.scroll_to_me(Some(Align::Center));
                    }
                    ui.add_space(size * 0.45);
                }
                ui.add_space(ui.available_height().max(200.0));
            });
            if ui.rect_contains_pointer(out.inner_rect) && ui.input(|i| i.smooth_scroll_delta.y.abs() > 0.5) {
                app.lyrics_scrolled = Some(std::time::Instant::now());
            }
            if let Some(at) = seek {
                app.player.seek(at);
                app.lyrics_scrolled = None;
            }
        }
    }
}

pub fn dialogs(app: &mut App, ctx: &egui::Context) {
    let Some(d) = app.dialog.take() else { return };
    let mut keep = true;
    let mut next = None;
    let modal = egui::Modal::new(egui::Id::new("dialog")).frame(Frame::new().fill(Color32::from_rgb(16, 16, 18)).stroke(Stroke::new(1.0, Color32::from_white_alpha(20))).corner_radius(CornerRadius::same(24)).inner_margin(Margin::same(26)));
    let d = match d {
        Dialog::NewPlaylist { mut name, tracks } => {
            let r = modal.show(ctx, |ui| {
                ui.set_width(380.0);
                ui.label(job("Новый плейлист", font(24.0, 800), TEXT, -0.6));
                if !tracks.is_empty() {
                    ui.label(RichText::new(format!("С песнями: {}", tracks.len())).color(DIM));
                }
                ui.add_space(10.0);
                let e = ui.add(egui::TextEdit::singleline(&mut name).hint_text("Название").desired_width(f32::INFINITY).margin(Margin::symmetric(12, 8)));
                e.request_focus();
                ui.add_space(12.0);
                let mut done = false;
                ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                    if pill(ui, None, "Создать", true).clicked() || ui.input(|i| i.key_pressed(egui::Key::Enter)) {
                        done = true;
                    }
                    if pill(ui, None, "Отмена", false).clicked() {
                        keep = false;
                    }
                });
                done
            });
            if r.inner {
                let id = app.lib.new_playlist(&name, tracks.clone());
                next = Some(Page::Playlist(id));
                keep = false;
            }
            if r.should_close() {
                keep = false;
            }
            Dialog::NewPlaylist { name, tracks }
        }
        Dialog::Rename { id, mut name } => {
            let r = modal.show(ctx, |ui| {
                ui.set_width(380.0);
                ui.label(job("Переименовать", font(24.0, 800), TEXT, -0.6));
                ui.add_space(10.0);
                ui.add(egui::TextEdit::singleline(&mut name).desired_width(f32::INFINITY).margin(Margin::symmetric(12, 8))).request_focus();
                ui.add_space(12.0);
                let mut done = false;
                ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                    if pill(ui, None, "Готово", true).clicked() || ui.input(|i| i.key_pressed(egui::Key::Enter)) {
                        done = true;
                    }
                    if pill(ui, None, "Отмена", false).clicked() {
                        keep = false;
                    }
                });
                done
            });
            if r.inner && !name.trim().is_empty() {
                if let Some(p) = app.lib.playlist_mut(id) {
                    p.title = name.trim().to_string();
                }
                keep = false;
            }
            if r.should_close() {
                keep = false;
            }
            Dialog::Rename { id, name }
        }
        Dialog::Delete { id } => {
            let title = app.lib.playlist(id).map(|p| p.title.clone()).unwrap_or_default();
            let r = modal.show(ctx, |ui| {
                ui.set_width(380.0);
                ui.label(job(&format!("Удалить «{title}»?"), font(22.0, 800), TEXT, -0.5));
                ui.label(RichText::new("Песни останутся в поиске и в любимом").color(DIM));
                ui.add_space(12.0);
                let mut done = false;
                ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                    if pill(ui, Some(ic::TRASH), "Удалить", true).clicked() {
                        done = true;
                    }
                    if pill(ui, None, "Отмена", false).clicked() {
                        keep = false;
                    }
                });
                done
            });
            if r.inner {
                app.lib.playlists.retain(|p| p.id != id);
                app.lib.dirty = true;
                if app.page == Page::Playlist(id) {
                    next = Some(Page::Home);
                }
                keep = false;
            }
            if r.should_close() {
                keep = false;
            }
            Dialog::Delete { id }
        }
    };
    if keep {
        app.dialog = Some(d);
    }
    if let Some(p) = next {
        app.go(p);
    }
}

pub fn toasts(app: &mut App, ctx: &egui::Context) {
    app.toasts.retain(|(_, at)| at.elapsed() < Duration::from_millis(3200));
    if app.toasts.is_empty() {
        return;
    }
    ctx.request_repaint_after(Duration::from_millis(16));
    let screen = ctx.content_rect();
    let lift = if app.page == Page::Playing { 40.0 } else { 150.0 };
    egui::Area::new(egui::Id::new("toasts")).fixed_pos(egui::pos2(screen.center().x - 200.0, screen.bottom() - lift)).order(egui::Order::Tooltip).show(ctx, |ui| {
        ui.set_width(400.0);
        ui.vertical_centered(|ui| {
            for (t, at) in app.toasts.iter().rev().take(3) {
                let age = at.elapsed().as_secs_f32();
                let inn = widgets::ease_out_cubic(age / 0.35);
                let out = 1.0 - ((age - 2.8) / 0.4).clamp(0.0, 1.0);
                let fx = widgets::Fx { a: (inn * out).min(1.0) - 0.0001, dy: (1.0 - inn) * 18.0 + (1.0 - out) * 8.0 };
                widgets::appear(ui, fx, |ui| Frame::new()
                    .fill(Color32::from_rgba_premultiplied(18, 18, 21, 240))
                    .stroke(Stroke::new(1.0, Color32::from_white_alpha(22)))
                    .corner_radius(CornerRadius::same(22))
                    .shadow(egui::Shadow { offset: [0, 10], blur: 30, spread: 0, color: Color32::from_black_alpha(180) })
                    .inner_margin(Margin::symmetric(20, 11))
                    .show(ui, |ui| {
                        ui.label(RichText::new(t).color(TEXT).font(font(14.0, 500)));
                    }));
                ui.add_space(6.0);
            }
        });
    });
}

#[allow(dead_code)]
fn fmt_time(s: f64) -> String {
    time(s)
}

#[allow(dead_code)]
fn icon(c: char) -> RichText {
    icon_text(c, 16.0, false)
}
