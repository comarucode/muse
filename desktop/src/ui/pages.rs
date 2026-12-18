//! The sidebar and the pages in the middle.

use std::collections::HashSet;
use std::time::Duration;

use egui::{Align, Color32, CornerRadius, FontFamily, FontId, Frame, Layout, Margin, Rect, RichText, Sense, Stroke, Ui, Vec2};

use super::theme::*;
use super::widgets::{self, ic, icon_text, pill, Act, RowCtx};
use super::{App, Dialog, Found, ImportTarget, LyricsState, Page, SourcePick};
use crate::model::{time, Track};
use crate::sources::lyrics::{self, Lyrics};

fn nav(ui: &mut Ui, icon: char, label: &str, on: bool) -> egui::Response {
    let (rect, resp) = ui.allocate_exact_size(Vec2::new(ui.available_width(), 38.0), Sense::click());
    let p = ui.painter();
    if on {
        p.rect_filled(rect, CornerRadius::same(8), HOVER2);
    } else if resp.hovered() {
        p.rect_filled(rect, CornerRadius::same(8), HOVER);
    }
    let col = if on || resp.hovered() { TEXT } else { DIM };
    p.text(egui::pos2(rect.left() + 22.0, rect.center().y), egui::Align2::CENTER_CENTER, icon.to_string(), FontId::new(19.0, FontFamily::Name(if on { "ph-fill" } else { "ph" }.into())), col);
    p.text(egui::pos2(rect.left() + 44.0, rect.center().y), egui::Align2::LEFT_CENTER, label, FontId::proportional(14.5), col);
    resp.on_hover_cursor(egui::CursorIcon::PointingHand)
}

fn small_nav(ui: &mut Ui, images: &mut super::images::Images, t: Option<&Track>, label: &str, sub: &str, on: bool) -> egui::Response {
    let (rect, resp) = ui.allocate_exact_size(Vec2::new(ui.available_width(), 48.0), Sense::click());
    if on {
        ui.painter().rect_filled(rect, CornerRadius::same(8), HOVER2);
    } else if resp.hovered() {
        ui.painter().rect_filled(rect, CornerRadius::same(8), HOVER);
    }
    let c = Rect::from_min_size(rect.min + Vec2::new(8.0, 6.0), Vec2::splat(36.0));
    widgets::paint_cover(ui, images, t, c, 6, false);
    let tf = FontId::proportional(13.5);
    let sf = FontId::proportional(11.5);
    let w = rect.width() - 64.0;
    let p = ui.painter();
    p.text(egui::pos2(c.right() + 10.0, rect.center().y - 8.0), egui::Align2::LEFT_CENTER, widgets::elide(ui, label, &tf, w), tf, if on { TEXT } else { Color32::from_gray(220) });
    p.text(egui::pos2(c.right() + 10.0, rect.center().y + 9.0), egui::Align2::LEFT_CENTER, widgets::elide(ui, sub, &sf, w), sf, DIM);
    resp.on_hover_cursor(egui::CursorIcon::PointingHand)
}

pub fn sidebar(app: &mut App, ui: &mut Ui) {
    egui::Panel::left("side")
        .exact_size(250.0)
        .resizable(false)
        .frame(Frame::new().fill(SIDE).inner_margin(Margin { left: 12, right: 12, top: 16, bottom: 8 }))
        .show(ui, |ui| {
            ui.horizontal(|ui| {
                ui.add_space(8.0);
                ui.label(RichText::new("Muse").size(24.0).strong().color(TEXT));
            });
            ui.add_space(14.0);
            let page = app.page.clone();
            if nav(ui, ic::HOME, "Главная", page == Page::Home).clicked() {
                app.go(Page::Home);
            }
            if nav(ui, ic::SEARCH, "Поиск", page == Page::Search).clicked() {
                app.go(Page::Search);
                app.focus_search = 3;
            }
            if nav(ui, ic::IMPORT, "Импорт", page == Page::Import).clicked() {
                app.go(Page::Import);
            }
            ui.add_space(10.0);
            ui.painter().hline(ui.min_rect().x_range(), ui.cursor().top(), Stroke::new(1.0, LINE));
            ui.add_space(10.0);
            ui.horizontal(|ui| {
                ui.add_space(8.0);
                ui.label(RichText::new("Медиатека").size(13.0).color(FAINT));
                widgets::right_aligned(ui, |ui| {
                    if widgets::icon_button(ui, ic::PLUS, 16.0, false, "Новый плейлист").clicked() {
                        app.dialog = Some(Dialog::NewPlaylist { name: String::new(), tracks: vec![] });
                    }
                });
            });
            ui.add_space(4.0);
            let room = (ui.available_height() - 50.0).max(80.0);
            egui::ScrollArea::vertical().max_height(room).auto_shrink([false, false]).show(ui, |ui| {
                let liked_n = app.lib.liked.len();
                if nav(ui, ic::HEART, &format!("Любимое · {liked_n}"), page == Page::Liked).clicked() {
                    app.go(Page::Liked);
                }
                if nav(ui, ic::FOLDER, "Мои файлы", page == Page::Local).clicked() {
                    app.go(Page::Local);
                }
                if nav(ui, ic::HISTORY, "Недавнее", page == Page::History).clicked() {
                    app.go(Page::History);
                }
                ui.add_space(8.0);
                let lists: Vec<(u64, String, usize, Option<Track>)> =
                    app.lib.playlists.iter().map(|p| (p.id, p.title.clone(), p.tracks.len(), p.tracks.iter().find(|t| t.art.is_some()).or(p.tracks.first()).cloned())).collect();
                for (id, title, n, first) in lists {
                    let r = small_nav(ui, &mut app.images, first.as_ref(), &title, &format!("Плейлист · {n}"), page == Page::Playlist(id));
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
            ui.painter().hline(ui.min_rect().x_range(), ui.cursor().top() + 2.0, Stroke::new(1.0, LINE));
            ui.add_space(8.0);
            if nav(ui, ic::GEAR, "Настройки", page == Page::Settings).clicked() {
                app.go(Page::Settings);
            }
        });
}

fn row_ctx_data(app: &App) -> (HashSet<i64>, Vec<(u64, String)>) {
    (app.lib.liked.iter().map(|t| t.id).collect(), app.lib.playlists.iter().map(|p| (p.id, p.title.clone())).collect())
}

pub fn central(app: &mut App, ui: &mut Ui) {
    egui::CentralPanel::no_frame()
        .frame(Frame::new().fill(BG).inner_margin(Margin { left: 28, right: 20, top: 14, bottom: 0 }))
        .show(ui, |ui| {
            // The big player is washed in the colour of its cover.
            // Other pages keep only a faint trace of it at the top.
            if app.player.current().is_some() {
                let m = ui.max_rect();
                let full = Rect::from_min_max(egui::pos2(m.left() - 28.0, m.top() - 14.0), egui::pos2(m.right() + 20.0, m.bottom()));
                let big = app.page == Page::Playing;
                let h = if big { full.height() * 0.8 } else { 300.0_f32.min(full.height()) };
                let top = Rect::from_min_max(full.min, egui::pos2(full.right(), full.top() + h));
                widgets::vgradient(ui.painter(), top, app.glow().gamma_multiply(if big { 0.55 } else { 0.16 }), Color32::TRANSPARENT);
            }
            // Back.
            ui.horizontal(|ui| {
                let can = app.can_go_back();
                let r = widgets::icon_button(ui, ic::BACK, 18.0, false, "Назад (Esc)");
                if r.clicked() && can {
                    app.go_back();
                }
                if app.page != Page::Search {
                    ui.add_space(8.0);
                    let hint = RichText::new("Что послушаем?  Ctrl+F").color(FAINT);
                    let (rect, resp) = ui.allocate_exact_size(Vec2::new(300.0_f32.min(ui.available_width() - 20.0), 36.0), Sense::click());
                    ui.painter().rect_filled(rect, CornerRadius::same(18), if resp.hovered() { HOVER2 } else { CARD });
                    ui.painter().text(rect.left_center() + Vec2::new(20.0, 0.0), egui::Align2::CENTER_CENTER, ic::SEARCH.to_string(), FontId::new(16.0, FontFamily::Name("ph".into())), DIM);
                    ui.painter().text(rect.left_center() + Vec2::new(38.0, 0.0), egui::Align2::LEFT_CENTER, hint.text(), FontId::proportional(13.5), FAINT);
                    if resp.on_hover_cursor(egui::CursorIcon::Text).clicked() {
                        app.go(Page::Search);
                        app.focus_search = 3;
                    }
                }
            });
            ui.add_space(8.0);
            match app.page.clone() {
                Page::Home => home(app, ui),
                Page::Search => search(app, ui),
                Page::Liked => {
                    let list = app.lib.liked.clone();
                    list_page(app, ui, "Любимое", &format!("{} · сердце в любом списке добавляет сюда", count(&list)), list, None, false);
                }
                Page::Local => local(app, ui),
                Page::History => {
                    let list = app.lib.history.clone();
                    list_page(app, ui, "Недавнее", "Что дослушано до конца или дольше полуминуты", list, None, false);
                }
                Page::Playlist(id) => match app.lib.playlist(id).cloned() {
                    Some(p) => list_page(app, ui, &p.title, &count(&p.tracks), p.tracks, Some(id), false),
                    None => widgets::empty(ui, ic::PLAYLIST, "Плейлиста больше нет", ""),
                },
                Page::View(..) => view(app, ui),
                Page::Import => import(app, ui),
                Page::Settings => settings(app, ui),
                Page::Playing => playing(app, ui),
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
    let word = songs(n);
    let word = word.trim_start_matches(|c: char| c.is_ascii_digit()).trim();
    if secs >= 3600 {
        format!("{n} {word} · {} ч {} мин", secs / 3600, secs / 60 % 60)
    } else {
        format!("{n} {word} · {} мин", secs / 60)
    }
}

fn header(app: &mut App, ui: &mut Ui, title: &str, sub: &str, list: &[Track], art_of: Option<&Track>) -> (bool, bool) {
    let mut play = false;
    let mut shuffle = false;
    ui.horizontal(|ui| {
        widgets::cover(ui, &mut app.images, art_of.or(list.first()), 132.0, 12, true);
        ui.add_space(16.0);
        ui.vertical(|ui| {
            ui.add_space(14.0);
            ui.label(RichText::new(title).size(32.0).strong().color(TEXT));
            ui.label(RichText::new(sub).size(13.5).color(DIM));
            ui.add_space(12.0);
            ui.horizontal(|ui| {
                if !list.is_empty() {
                    play = pill(ui, Some(ic::PLAY), "Слушать", true).clicked();
                    shuffle = pill(ui, Some(ic::SHUFFLE), "Вперемешку", false).clicked();
                }
            });
        });
    });
    ui.add_space(14.0);
    (play, shuffle)
}

fn list_page(app: &mut App, ui: &mut Ui, title: &str, sub: &str, list: Vec<Track>, playlist: Option<u64>, local: bool) {
    let (play, shuffle) = header(app, ui, title, sub, &list, list.iter().find(|t| t.art.is_some()));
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
            if ui.add(egui::Button::new(RichText::new(format!("{}  В очередь", ic::QUEUE)))).clicked() {
                app.act(Act::Enqueue(list.clone()));
            }
            if ui.button(format!("{}  Сохранить файлом .muse", ic::EXPORT)).on_hover_text("Файл откроется в Muse на телефоне и на другом компьютере").clicked() {
                app.export(title, &list);
            }
        }
        if let Some(id) = playlist {
            if ui.button(format!("{}  Переименовать", ic::PENCIL)).clicked() {
                app.dialog = Some(Dialog::Rename { id, name: title.to_string() });
            }
            if ui.button(format!("{}  Удалить", ic::TRASH)).clicked() {
                app.dialog = Some(Dialog::Delete { id });
            }
        }
    });
    ui.add_space(8.0);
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
    let rc = RowCtx { liked: &liked, playing: app.player.current().map(|t| t.id), playlists: &playlists, in_playlist: playlist, local };
    let mut out = None;
    widgets::track_table(ui, &mut app.images, &list, &rc, title, &mut out);
    if let Some(a) = out {
        app.act(a);
    }
}

fn local(app: &mut App, ui: &mut Ui) {
    let list = app.lib.local.clone();
    ui.horizontal(|ui| {
        if pill(ui, Some(ic::FILE), "Добавить файлы", false).clicked() {
            if let Some(files) = rfd::FileDialog::new().add_filter("Музыка", &["mp3", "m4a", "mp4", "aac", "flac", "ogg", "oga", "wav", "aif", "aiff", "mka", "webm", "caf"]).pick_files() {
                app.add_files(files, false);
            }
        }
        if pill(ui, Some(ic::FOLDER), "Добавить папку", false).clicked() {
            if let Some(dir) = rfd::FileDialog::new().pick_folder() {
                app.add_files(vec![dir], false);
            }
        }
    });
    ui.add_space(10.0);
    list_page(app, ui, "Мои файлы", &format!("{} · играют прямо с диска, никуда не копируются", count(&list)), list, None, true);
}

fn home(app: &mut App, ui: &mut Ui) {
    egui::ScrollArea::vertical().auto_shrink([false, false]).show(ui, |ui| {
        let hour = {
            let secs = crate::model::now_secs() as i64 + local_offset();
            (secs / 3600).rem_euclid(24)
        };
        let hello = match hour {
            5..=11 => "Доброе утро",
            12..=17 => "Добрый день",
            18..=22 => "Добрый вечер",
            _ => "Доброй ночи",
        };
        widgets::page_title(ui, hello, None);

        // Muse Wave.
        let w = ui.available_width().min(980.0);
        let (rect, resp) = ui.allocate_exact_size(Vec2::new(w, 150.0), Sense::click());
        let p = ui.painter().with_clip_rect(rect.intersect(ui.clip_rect()));
        let a = accent_color();
        let hot = resp.hovered();
        p.rect_filled(rect, CornerRadius::same(18), if hot { Color32::from_rgb(22, 22, 28) } else { Color32::from_rgb(16, 16, 20) });
        let centre = rect.right_center() - Vec2::new(90.0, 0.0);
        // The rings stay inside the card: a clipped painter, not the whole page.
        let inner = p.with_clip_rect(rect.shrink(1.0).intersect(ui.clip_rect()));
        for k in 0..6 {
            let r = 38.0 + k as f32 * 24.0;
            inner.circle_stroke(centre, r, Stroke::new(1.2, a.gamma_multiply(0.5 - k as f32 * 0.07)));
        }
        p.circle_filled(centre, if hot { 32.0 } else { 30.0 }, a);
        p.text(centre + Vec2::new(1.0, 0.0), egui::Align2::CENTER_CENTER, (if app.wave_loading { ic::WAVE } else { ic::PLAY }).to_string(), FontId::new(24.0, FontFamily::Name("ph-fill".into())), on_accent(a));
        p.text(rect.left_top() + Vec2::new(28.0, 38.0), egui::Align2::LEFT_CENTER, "Muse Wave", FontId::proportional(28.0), TEXT);
        let words = if app.wave_loading { "Собираю волну…" } else { "Бесконечный поток по твоему вкусу: похожее на любимое и новое" };
        let room = (rect.width() - 28.0 - 250.0).max(120.0);
        let galley = ui.painter().layout(words.to_string(), FontId::proportional(14.0), DIM, room);
        p.galley(rect.left_top() + Vec2::new(28.0, 62.0), galley, DIM);
        p.text(rect.left_bottom() + Vec2::new(28.0, -20.0), egui::Align2::LEFT_CENTER, format!("в любимом {} · в истории {}", app.lib.liked.len(), app.lib.history.len()), FontId::proportional(12.5), FAINT);
        if resp.on_hover_cursor(egui::CursorIcon::PointingHand).clicked() {
            app.start_wave();
        }

        let side = 150.0;
        if !app.lib.history.is_empty() {
            widgets::section(ui, "Недавнее");
            let list: Vec<Track> = app.lib.history.iter().take(12).cloned().collect();
            shelf(app, ui, &list, side);
        }
        if !app.lib.playlists.is_empty() {
            widgets::section(ui, "Твои плейлисты");
            let lists: Vec<(u64, String, Vec<Track>)> = app.lib.playlists.iter().take(12).map(|p| (p.id, p.title.clone(), p.tracks.clone())).collect();
            egui::ScrollArea::horizontal().id_salt("pls").show(ui, |ui| {
                ui.horizontal(|ui| {
                    for (id, title, tracks) in lists {
                        let first = tracks.iter().find(|t| t.art.is_some()).or(tracks.first());
                        if widgets::card(ui, &mut app.images, first, &title, &count(&tracks), side).clicked() {
                            app.go(Page::Playlist(id));
                        }
                    }
                });
            });
        }
        widgets::section(ui, "В тренде на SoundCloud");
        if app.trending.is_empty() {
            match &app.trending_error {
                Some(e) => {
                    ui.label(RichText::new(format!("Не загрузилось: {e}")).color(BAD));
                    if ui.button("Ещё раз").clicked() {
                        app.load_trending();
                    }
                }
                None => {
                    ui.add(egui::Spinner::new());
                }
            }
        } else {
            let list = app.trending.clone();
            grid(app, ui, &list, side);
        }
        ui.add_space(30.0);
    });
}

fn local_offset() -> i64 {
    chrono::Local::now().offset().local_minus_utc() as i64
}

fn shelf(app: &mut App, ui: &mut Ui, list: &[Track], side: f32) {
    egui::ScrollArea::horizontal().id_salt(list.first().map(|t| t.id).unwrap_or(0)).show(ui, |ui| {
        ui.horizontal(|ui| {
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

fn grid(app: &mut App, ui: &mut Ui, list: &[Track], side: f32) {
    let w = ui.available_width();
    let per = ((w + 6.0) / (side + 26.0)).floor().max(1.0) as usize;
    // Stretch the cards a little so the grid fills the row instead of leaving a gap.
    let side = ((w + 6.0) / per as f32 - 26.0).clamp(side, side * 1.4);
    for chunk in list.chunks(per).enumerate() {
        ui.horizontal(|ui| {
            for (k, t) in chunk.1.iter().enumerate() {
                let i = chunk.0 * per + k;
                let r = widgets::card(ui, &mut app.images, Some(t), &t.title, &t.artist, side);
                if r.clicked() {
                    app.player.play_list(list.to_vec(), i);
                }
                card_menu(app, &r, list, i);
            }
        });
    }
}

fn card_menu(app: &mut App, r: &egui::Response, list: &[Track], i: usize) {
    let mut out = None;
    let (liked, playlists) = row_ctx_data(app);
    let rc = RowCtx { liked: &liked, playing: None, playlists: &playlists, in_playlist: None, local: false };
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

fn search(app: &mut App, ui: &mut Ui) {
    ui.horizontal(|ui| {
        let w = ui.available_width().min(560.0);
        let edit = egui::TextEdit::singleline(&mut app.query)
            .hint_text("Песня, исполнитель или альбом")
            .desired_width(w)
            .font(FontId::proportional(16.0))
            .margin(Margin::symmetric(14, 9));
        let r = ui.add(edit);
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
    });
    ui.add_space(10.0);
    ui.horizontal(|ui| {
        for (s, label) in [(SourcePick::All, "Везде"), (SourcePick::YouTube, "YouTube Music"), (SourcePick::SoundCloud, "SoundCloud")] {
            let on = app.source == s;
            let text = RichText::new(label).color(if on { on_accent(accent_color()) } else { TEXT });
            let b = egui::Button::new(text).fill(if on { accent_color() } else { CARD }).corner_radius(CornerRadius::same(16));
            if ui.add(b).clicked() && !on {
                app.source = s;
                app.search_if_new();
            }
        }
        if app.searching {
            ui.add_space(8.0);
            ui.add(egui::Spinner::new());
        }
    });
    ui.add_space(10.0);
    if let Some(e) = &app.search_error {
        ui.label(RichText::new(format!("Поиск не удался: {e}")).color(BAD));
        return;
    }
    if app.results.is_empty() {
        if app.query.trim().is_empty() {
            widgets::empty(ui, ic::SEARCH, "Ищи на YouTube Music и SoundCloud сразу", "Enter — искать, двойной клик — слушать, правый клик — меню");
        } else if !app.searching {
            widgets::empty(ui, ic::SEARCH, "Ничего не нашлось", "Попробуй написать иначе или выбери другой сервис");
        }
        return;
    }
    let list = app.results.clone();
    let (liked, playlists) = row_ctx_data(app);
    let rc = RowCtx { liked: &liked, playing: app.player.current().map(|t| t.id), playlists: &playlists, in_playlist: None, local: false };
    let mut out = None;
    widgets::track_table(ui, &mut app.images, &list, &rc, "results", &mut out);
    if let Some(a) = out {
        app.act(a);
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
    let (play, shuffle) = header(app, ui, title, sub, &list, cover.as_ref());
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
        if ui.button(format!("{}  Сохранить как плейлист", ic::PLUS)).clicked() {
            let id = app.lib.new_playlist(title, list.clone());
            app.toast("Плейлист сохранён");
            app.go(Page::Playlist(id));
        }
        if ui.button(format!("{}  Сохранить файлом .muse", ic::EXPORT)).clicked() {
            app.export(title, &list);
        }
    });
    ui.add_space(8.0);
    let (liked, playlists) = row_ctx_data(app);
    let rc = RowCtx { liked: &liked, playing: app.player.current().map(|t| t.id), playlists: &playlists, in_playlist: None, local: false };
    let mut out = None;
    widgets::track_table(ui, &mut app.images, &list, &rc, title, &mut out);
    if let Some(a) = out {
        app.act(a);
    }
}

fn import(app: &mut App, ui: &mut Ui) {
    egui::ScrollArea::vertical().auto_shrink([false, false]).show(ui, |ui| {
        widgets::page_title(ui, "Импорт", Some("Плейлисты из Яндекс Музыки, Spotify, файлов .muse с телефона и Dotify"));
        Frame::new().fill(CARD).corner_radius(CornerRadius::same(14)).inner_margin(Margin::same(18)).show(ui, |ui| {
            ui.label(RichText::new("По ссылке").size(16.0).strong());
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
            ui.label(RichText::new("Из файла").size(16.0).strong());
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
        ui.label(RichText::new(&list.title).size(24.0).strong());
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
    egui::ScrollArea::vertical().auto_shrink([false, false]).show(ui, |ui| {
        widgets::page_title(ui, "Настройки", None);
        let card = |ui: &mut Ui, title: &str, add: &mut dyn FnMut(&mut Ui)| {
            Frame::new().fill(CARD).corner_radius(CornerRadius::same(14)).inner_margin(Margin::same(18)).show(ui, |ui| {
                ui.set_width(ui.available_width().min(760.0));
                ui.label(RichText::new(title).size(16.0).strong());
                ui.add_space(8.0);
                add(ui);
            });
            ui.add_space(12.0);
        };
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
                    ui.add_sized([190.0, 20.0], egui::Label::new(RichText::new(k).strong()));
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

/// The big «now playing» page: a large cover and the words beside it.
fn playing(app: &mut App, ui: &mut Ui) {
    let Some(t) = app.player.current().cloned() else {
        widgets::empty(ui, ic::VINYL, "Ничего не играет", "Включи что-нибудь");
        return;
    };
    app.want_lyrics(&t);
    let avail = ui.available_size();
    let side = (avail.y - 120.0).min(avail.x * 0.42).clamp(200.0, 560.0);
    ui.horizontal_top(|ui| {
        ui.vertical(|ui| {
            ui.set_width(side);
            ui.add_space(10.0);
            widgets::cover(ui, &mut app.images, Some(&t), side, 16, true);
            ui.add_space(14.0);
            ui.label(RichText::new(&t.title).size(26.0).strong());
            ui.label(RichText::new(&t.artist).size(16.0).color(DIM));
            let fmt = match &app.player.format {
                Some(f) => format!("{} · {f}", app.player.provider),
                None => app.player.provider.clone(),
            };
            ui.label(RichText::new(fmt).size(12.5).color(FAINT));
        });
        ui.add_space(30.0);
        ui.vertical(|ui| {
            // No words to show: the column tells what comes next instead.
            let wordless = matches!(app.lyrics.get(&t.id), Some(LyricsState::Ready(Lyrics::None | Lyrics::Instrumental)) | Some(LyricsState::Failed(_)));
            if wordless {
                up_next(app, ui);
            } else {
                lyrics_view(app, ui, &t, app.settings.lyrics_size + 6.0, "big-lyrics");
            }
        });
    });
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
    ui.label(RichText::new("Дальше").size(22.0).strong());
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
            let out = egui::ScrollArea::vertical().id_salt(id).auto_shrink([false, false]).show(ui, |ui| {
                ui.add_space(ui.available_height() * 0.3);
                for (i, l) in lines.iter().enumerate() {
                    let text = if l.text.is_empty() { "♪".to_string() } else { l.text.clone() };
                    let on = Some(i) == cur;
                    let past = cur.is_some_and(|c| i < c);
                    let col = if on { TEXT } else if past { Color32::from_gray(110) } else { Color32::from_gray(80) };
                    let r = ui.add(egui::Label::new(RichText::new(text).size(size).strong().color(col)).sense(Sense::click()).wrap());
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
    let modal = egui::Modal::new(egui::Id::new("dialog")).frame(Frame::new().fill(Color32::from_rgb(20, 20, 24)).corner_radius(CornerRadius::same(16)).inner_margin(Margin::same(22)));
    let d = match d {
        Dialog::NewPlaylist { mut name, tracks } => {
            let r = modal.show(ctx, |ui| {
                ui.set_width(380.0);
                ui.label(RichText::new("Новый плейлист").size(20.0).strong());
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
                ui.label(RichText::new("Переименовать").size(20.0).strong());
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
                ui.label(RichText::new(format!("Удалить «{title}»?")).size(20.0).strong());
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
    ctx.request_repaint_after(Duration::from_millis(200));
    let screen = ctx.content_rect();
    egui::Area::new(egui::Id::new("toasts")).fixed_pos(egui::pos2(screen.center().x - 200.0, screen.bottom() - 150.0)).order(egui::Order::Tooltip).show(ctx, |ui| {
        ui.set_width(400.0);
        ui.vertical_centered(|ui| {
            for (t, _) in app.toasts.iter().rev().take(3) {
                Frame::new().fill(Color32::from_rgb(235, 235, 240)).corner_radius(CornerRadius::same(18)).inner_margin(Margin::symmetric(16, 9)).show(ui, |ui| {
                    ui.label(RichText::new(t).color(Color32::BLACK).size(13.5));
                });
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
