//! Muse Setup: puts Muse on the computer and takes it away again, in Muse's
//! own look: a black frameless window, the engraved planet turning on the
//! right, the live cursor, screens that come in line by line.
//!
//! `Muse-<v>-setup.exe` installs (the payload is glued to its end, see
//! install.rs); `uninstall.exe` in Muse's folder is the same program without
//! the payload and removes. `--silent` does either without a window.

#![cfg_attr(windows, windows_subsystem = "windows")]
#![allow(deprecated)]

mod install;
#[allow(dead_code)]
#[path = "../../src/ui/theme.rs"]
mod theme;
#[allow(dead_code)]
#[path = "../../src/ui/planet.rs"]
mod planet;
#[allow(dead_code)]
#[path = "../../src/ui/cursor.rs"]
mod cursor;

use std::path::PathBuf;
use std::sync::Arc;

use egui::{Align2, Color32, CornerRadius, CursorIcon, FontFamily, FontId, Id, Pos2, Rect, Sense, Stroke, Ui, Vec2, ViewportCommand};
use install::{Installed, Options, Payload, Shared};
use theme::{font, DIM, FAINT, TEXT};

const W: f32 = 920.0;
const H: f32 = 600.0;
const LEFT: f32 = 64.0;
const COL: f32 = 430.0;

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let has = |f: &str| args.iter().any(|a| a == f);
    let value = |f: &str| args.iter().position(|a| a == f).and_then(|i| args.get(i + 1)).cloned();
    let payload = install::payload();
    let uninstalling = has("--uninstall") || payload.is_none();
    if has("--version") {
        println!("Muse Setup {}", payload.as_ref().map(|p| p.manifest.version.clone()).unwrap_or_else(|| "(uninstaller)".into()));
        return;
    }
    if has("--silent") {
        let p = Shared::default();
        let r = if uninstalling {
            let dir = uninstall_dir();
            let r = install::uninstall(&dir, has("--wipe"), &p);
            install::delete_self_later(&dir);
            r
        } else {
            let o = Options {
                dir: value("--dir").map(PathBuf::from).unwrap_or_else(install::default_dir),
                desktop: !has("--no-desktop"),
                assoc_muse: !has("--no-assoc"),
                assoc_audio: !has("--no-audio"),
                launch: has("--launch"),
            };
            let r = install::install(payload.as_ref().unwrap(), &o, &p);
            if r.is_ok() && o.launch {
                install::launch(&o.dir);
            }
            r
        };
        if let Err(e) = r {
            eprintln!("{e}");
            std::process::exit(1);
        }
        return;
    }
    let icon = image::load_from_memory(include_bytes!("../../assets/icon.png")).ok().map(|i| {
        let i = i.to_rgba8();
        egui::IconData { width: i.width(), height: i.height(), rgba: i.into_raw() }
    });
    let mut viewport = egui::ViewportBuilder::default()
        .with_title(if uninstalling { "Удаление Muse" } else { "Установка Muse" })
        .with_app_id("muse-setup")
        .with_inner_size([W, H])
        .with_resizable(false)
        .with_maximize_button(false)
        .with_decorations(false);
    if let Some(i) = icon {
        viewport = viewport.with_icon(Arc::new(i));
    }
    let options = eframe::NativeOptions { viewport, centered: true, ..Default::default() };
    let _ = eframe::run_native(
        "Muse Setup",
        options,
        Box::new(move |cc| {
            theme::install(&cc.egui_ctx);
            Ok(Box::new(App::new(payload, uninstalling)))
        }),
    );
}

/// The uninstaller lives in Muse's folder.
fn uninstall_dir() -> PathBuf {
    if let Some(d) = std::env::var_os("MUSE_SETUP_DIR") {
        return PathBuf::from(d);
    }
    std::env::current_exe().ok().and_then(|e| e.parent().map(|p| p.to_path_buf())).unwrap_or_else(install::default_dir)
}

#[derive(Clone, PartialEq)]
enum Page {
    Welcome,
    Options,
    Working,
    Done,
    Failed(String),
    Ask,
    Removed,
}

struct App {
    uninstalling: bool,
    page: Page,
    since: f64,
    payload: Option<Payload>,
    installed: Option<Installed>,
    opts: Options,
    wipe: bool,
    progress: Shared,
    shown: f32,
    step: String,
    planet: planet::Shared,
    motion: planet::Motion,
    cursor: cursor::Cursor,
    removed: bool,
}

impl App {
    fn new(payload: Option<Payload>, uninstalling: bool) -> Self {
        let installed = install::installed();
        let dir = if uninstalling { uninstall_dir() } else { install::default_dir() };
        App {
            uninstalling,
            page: if uninstalling { Page::Ask } else { Page::Welcome },
            since: 0.0,
            payload,
            installed,
            opts: Options { dir, desktop: true, assoc_muse: true, assoc_audio: true, launch: false },
            wipe: false,
            progress: Shared::default(),
            shown: 0.0,
            step: String::new(),
            planet: planet::Shared::default(),
            motion: planet::Motion::default(),
            cursor: cursor::Cursor::default(),
            removed: false,
        }
    }

    fn go(&mut self, ctx: &egui::Context, p: Page) {
        self.page = p;
        self.since = ctx.input(|i| i.time);
    }

    fn start(&mut self, ctx: &egui::Context) {
        *self.progress.lock().unwrap() = Default::default();
        self.shown = 0.0;
        self.step.clear();
        let p = self.progress.clone();
        if self.uninstalling {
            let dir = self.opts.dir.clone();
            let wipe = self.wipe;
            std::thread::spawn(move || {
                if let Err(e) = install::uninstall(&dir, wipe, &p) {
                    p.lock().unwrap().error = Some(e);
                }
            });
        } else {
            let Some(pay) = self.payload.clone() else { return };
            let o = self.opts.clone();
            std::thread::spawn(move || {
                if let Err(e) = install::install(&pay, &o, &p) {
                    p.lock().unwrap().error = Some(e);
                }
            });
        }
        self.go(ctx, Page::Working);
    }

    fn size_mb(&self) -> f32 {
        self.payload.as_ref().map(|p| p.manifest.size as f32 / 1_048_576.0).unwrap_or(0.0)
    }
}

impl eframe::App for App {
    fn clear_color(&self, _v: &egui::Visuals) -> [f32; 4] {
        [0.0, 0.0, 0.0, 1.0]
    }

    fn on_exit(&mut self, _gl: Option<&eframe::glow::Context>) {
        if self.removed {
            install::delete_self_later(&self.opts.dir);
        }
    }

    fn ui(&mut self, ui: &mut Ui, _frame: &mut eframe::Frame) {
        let ctx = ui.ctx().clone();
        let now = ctx.input(|i| i.time);
        if self.since == 0.0 {
            self.since = now;
        }
        let s = ctx.content_rect();
        ui.painter().rect_filled(s, CornerRadius::ZERO, Color32::BLACK);

        // Work in progress: ease the line toward where the work is.
        if self.page == Page::Working {
            let (frac, step, done, err) = {
                let g = self.progress.lock().unwrap();
                (g.frac, g.step.clone(), g.done, g.error.clone())
            };
            let dt = ctx.input(|i| i.stable_dt).min(0.05);
            self.shown += (frac - self.shown) * (1.0 - (-dt * 5.0).exp());
            if (frac - self.shown).abs() < 0.003 {
                self.shown = frac;
            }
            self.step = step;
            if let Some(e) = err {
                self.go(&ctx, Page::Failed(e));
            } else if done && self.shown > 0.995 {
                if self.uninstalling {
                    self.removed = true;
                    self.go(&ctx, Page::Removed);
                } else {
                    self.go(&ctx, Page::Done);
                }
            }
        }

        // The window moves by any empty spot.
        let bg = ui.interact(s, Id::new("bg"), Sense::click_and_drag());
        if bg.drag_started() {
            ctx.send_viewport_cmd(ViewportCommand::StartDrag);
        }

        // The planet, right, turning; faster while working, dim once Muse is gone.
        let pr = Rect::from_min_max(egui::pos2(s.left() + s.width() * 0.44, s.top()), s.max);
        let centre = egui::pos2(s.left() + s.width() * 0.735, s.top() + s.height() * 0.49);
        let alpha = ctx.animate_value_with_time(Id::new("planet-alpha"), if self.page == Page::Removed { 0.22 } else { 1.0 }, 1.2);
        let rise = ease(((now - 0.0).min(1.6) / 1.6) as f32);
        let scale = s.height() * (0.72 + 0.05 * rise);
        if !self.planet.failed() {
            planet::show(
                ui,
                &self.planet,
                &mut self.motion,
                pr,
                planet::Look { model: 0, lively: self.page == Page::Working, alpha: alpha * rise, scale: Some(scale), shift: centre - pr.center(), edge: 0.10, interactive: true, ..Default::default() },
            );
        } else {
            ui.painter().circle_filled(centre, scale * 0.22, Color32::from_white_alpha((200.0 * alpha) as u8));
        }
        // A shade from the left so the words stay clean.
        hgradient(ui.painter(), Rect::from_min_max(egui::pos2(s.left() + s.width() * 0.47, s.top()), egui::pos2(s.left() + s.width() * 0.62, s.bottom())), Color32::from_black_alpha(230), Color32::TRANSPARENT);

        // Wordmark.
        let p = ui.painter();
        let g = p.layout_no_wrap("Muse".into(), font(22.0, 800), TEXT);
        let wm = egui::pos2(s.left() + LEFT, s.top() + 26.0);
        let wr = Rect::from_min_size(wm, g.size());
        p.galley(wm, g, TEXT);
        let orbit = now as f32 * 1.4;
        p.circle_filled(egui::pos2(wr.right() + 5.0, wr.bottom() - 6.0) + Vec2::angled(orbit) * 2.0, 2.6, TEXT);

        match self.page.clone() {
            Page::Welcome => self.welcome(ui, now),
            Page::Options => self.options(ui, now),
            Page::Working => self.working(ui, now),
            Page::Done => self.done(ui, now),
            Page::Failed(e) => self.failed(ui, now, &e),
            Page::Ask => self.ask(ui, now),
            Page::Removed => self.gone(ui, now),
        }

        self.window_buttons(ui);
        // A hairline round the window, so it does not melt into a dark desktop.
        ui.painter().rect_stroke(s.shrink(0.5), CornerRadius::ZERO, Stroke::new(1.0, Color32::from_white_alpha(22)), egui::StrokeKind::Inside);
        self.cursor.draw(&ctx);
        ctx.request_repaint();
    }
}

// Pages.
impl App {
    fn welcome(&mut self, ui: &mut Ui, now: f64) {
        let ctx = ui.ctx().clone();
        let s = ctx.content_rect();
        let x = s.left() + LEFT;
        let since = self.since;
        let mut y = s.top() + 150.0;
        let a = fx(now, since, 0);
        let caps = match &self.installed {
            Some(i) if !i.version.is_empty() => format!("ОБНОВЛЕНИЕ · СЕЙЧАС СТОИТ {}", short(&i.version)),
            Some(_) => "ОБНОВЛЕНИЕ".to_string(),
            None => "УСТАНОВКА".to_string(),
        };
        caps_text(ui, egui::pos2(x, y + a.1), &caps, a.0);
        y += 24.0;
        let a = fx(now, since, 1);
        let r = text(ui, egui::pos2(x - 4.0, y + a.1), "Muse", font(104.0, 800), TEXT.gamma_multiply(a.0), -4.0, f32::INFINITY);
        let version = self.payload.as_ref().map(|p| short(&p.manifest.version)).unwrap_or_default();
        let vg = ui.painter().layout_no_wrap(version, font(15.0, 700), TEXT.gamma_multiply(a.0));
        let vr = Rect::from_min_size(egui::pos2(r.right() + 14.0, r.top() + 30.0 + a.1), vg.size() + Vec2::new(22.0, 12.0));
        ui.painter().rect_filled(vr, CornerRadius::same(255), Color32::from_white_alpha((26.0 * a.0) as u8));
        ui.painter().galley(vr.min + Vec2::new(11.0, 6.0), vg, TEXT);
        y = r.bottom() + 6.0;
        let a = fx(now, since, 2);
        let r = text(ui, egui::pos2(x, y + a.1), "YouTube Music, SoundCloud и твои файлы — в одном окне. Плейлисты с телефона, честный эквалайзер, тексты песен и живая планета.", font(16.5, 400), DIM.gamma_multiply(a.0), 0.0, COL);
        y = r.bottom() + 40.0;
        let a = fx(now, since, 3);
        let main = if self.installed.is_some() { "Обновить" } else { "Установить" };
        let go = pill(ui, "go", Rect::from_min_size(egui::pos2(x, y + a.1), Vec2::new(196.0, 56.0)), main, Kind::Primary, a.0);
        let more = pill(ui, "more", Rect::from_min_size(egui::pos2(x + 210.0, y + a.1), Vec2::new(150.0, 56.0)), "Настроить", Kind::Secondary, a.0);
        let enter = ui.input(|i| i.key_pressed(egui::Key::Enter));
        if go.clicked() || enter {
            self.start(&ctx);
        } else if more.clicked() {
            self.go(&ctx, Page::Options);
        }
        let a = fx(now, since, 5);
        let foot = format!("{} · {:.0} МБ на диске · без прав администратора", self.opts.dir.display(), self.size_mb().max(1.0));
        let f = font(12.0, 500);
        let line = elide(ui, &foot, &f, s.width() * 0.5);
        ui.painter().text(egui::pos2(x, s.bottom() - 40.0), Align2::LEFT_CENTER, line, f, FAINT.gamma_multiply(a.0));
    }

    fn options(&mut self, ui: &mut Ui, now: f64) {
        let ctx = ui.ctx().clone();
        let s = ctx.content_rect();
        let x = s.left() + LEFT;
        let since = self.since;
        let mut y = s.top() + 96.0;
        let a = fx(now, since, 0);
        caps_text(ui, egui::pos2(x, y + a.1), "НАСТРОЙКА", a.0);
        y += 22.0;
        let a = fx(now, since, 1);
        let r = text(ui, egui::pos2(x - 2.0, y + a.1), "Как поставить", font(46.0, 800), TEXT.gamma_multiply(a.0), -1.6, f32::INFINITY);
        y = r.bottom() + 20.0;
        // The folder.
        let a = fx(now, since, 2);
        let card = Rect::from_min_size(egui::pos2(x, y + a.1), Vec2::new(COL, 64.0));
        ui.painter().rect_filled(card, CornerRadius::same(18), Color32::from_white_alpha((12.0 * a.0) as u8));
        ui.painter().text(card.left_center() + Vec2::new(26.0, 0.0), Align2::CENTER_CENTER, '\u{e256}'.to_string(), FontId::new(20.0, FontFamily::Name("ph".into())), TEXT.gamma_multiply(a.0));
        ui.painter().text(egui::pos2(card.left() + 50.0, card.center().y - 10.0), Align2::LEFT_CENTER, "Папка", font(11.5, 600), DIM.gamma_multiply(a.0));
        let pf = font(14.0, 500);
        let path = elide(ui, &self.opts.dir.display().to_string(), &pf, COL - 170.0);
        ui.painter().text(egui::pos2(card.left() + 50.0, card.center().y + 9.0), Align2::LEFT_CENTER, path, pf, TEXT.gamma_multiply(a.0));
        let change = pill(ui, "pick", Rect::from_min_size(egui::pos2(card.right() - 112.0, card.center().y - 18.0), Vec2::new(98.0, 36.0)), "Изменить", Kind::Secondary, a.0);
        if change.clicked() {
            if let Some(d) = rfd::FileDialog::new().set_title("Куда поставить Muse").set_directory(self.opts.dir.parent().unwrap_or(&self.opts.dir)).pick_folder() {
                self.opts.dir = install::in_folder(&d);
            }
        }
        y = card.bottom() + 14.0;
        let rows: [(&str, &str); 3] = [
            ("Ярлык на рабочем столе", "В «Пуске» Muse будет в любом случае"),
            ("Открывать .muse в Muse", "Плейлисты с телефона — двойным кликом"),
            ("Muse в «Открыть с помощью»", "MP3, FLAC, OGG, WAV — плеер Windows не меняю"),
        ];
        for (i, (t, sub)) in rows.iter().enumerate() {
            let a = fx(now, since, 3 + i);
            let rect = Rect::from_min_size(egui::pos2(x, y + a.1), Vec2::new(COL, 62.0));
            let v = match i {
                0 => &mut self.opts.desktop,
                1 => &mut self.opts.assoc_muse,
                _ => &mut self.opts.assoc_audio,
            };
            toggle(ui, &format!("opt{i}"), rect, t, sub, v, a.0);
            y += 68.0;
        }
        y += 14.0;
        let a = fx(now, since, 6);
        let main = if self.installed.is_some() { "Обновить" } else { "Установить" };
        let go = pill(ui, "go2", Rect::from_min_size(egui::pos2(x, y + a.1), Vec2::new(196.0, 54.0)), main, Kind::Primary, a.0);
        let back = pill(ui, "back", Rect::from_min_size(egui::pos2(x + 210.0, y + a.1), Vec2::new(120.0, 54.0)), "Назад", Kind::Secondary, a.0);
        if go.clicked() || ui.input(|i| i.key_pressed(egui::Key::Enter)) {
            self.start(&ctx);
        } else if back.clicked() || ui.input(|i| i.key_pressed(egui::Key::Escape)) {
            self.go(&ctx, Page::Welcome);
        }
    }

    fn working(&mut self, ui: &mut Ui, now: f64) {
        let s = ui.ctx().content_rect();
        let x = s.left() + LEFT;
        let since = self.since;
        let mut y = s.top() + 160.0;
        let a = fx(now, since, 0);
        caps_text(ui, egui::pos2(x, y + a.1), if self.uninstalling { "УДАЛЯЮ" } else if self.installed.is_some() { "ОБНОВЛЯЮ" } else { "УСТАНАВЛИВАЮ" }, a.0);
        y += 18.0;
        let a = fx(now, since, 1);
        let pct = (self.shown * 100.0).floor() as i32;
        let r = text(ui, egui::pos2(x - 6.0, y + a.1), &format!("{pct}"), font(150.0, 800), TEXT.gamma_multiply(a.0), -6.0, f32::INFINITY);
        ui.painter().text(egui::pos2(r.right() + 8.0, r.top() + 46.0 + a.1), Align2::LEFT_CENTER, "%", font(34.0, 800), DIM.gamma_multiply(a.0));
        y = r.bottom() + 18.0;
        let a = fx(now, since, 2);
        // The line, with a bright head that breathes.
        let line = Rect::from_min_size(egui::pos2(x, y + a.1), Vec2::new(COL, 4.0));
        let p = ui.painter();
        p.rect_filled(line, CornerRadius::same(2), Color32::from_white_alpha((34.0 * a.0) as u8));
        let fill = Rect::from_min_max(line.min, egui::pos2(line.left() + line.width() * self.shown, line.bottom()));
        p.rect_filled(fill, CornerRadius::same(2), TEXT.gamma_multiply(a.0));
        let head = egui::pos2(fill.right(), line.center().y);
        let pulse = 0.5 + 0.5 * (now as f32 * 5.0).sin();
        for (r, al) in [(16.0, 18.0), (10.0, 40.0), (6.0, 90.0)] {
            p.circle_filled(head, r * (0.8 + 0.2 * pulse), Color32::from_white_alpha((al * a.0) as u8));
        }
        p.circle_filled(head, 4.0, TEXT.gamma_multiply(a.0));
        y += 30.0;
        let f = font(14.0, 500);
        let step = elide(ui, &self.step, &f, COL);
        ui.painter().text(egui::pos2(x, y + a.1), Align2::LEFT_CENTER, step, f, DIM.gamma_multiply(a.0));
    }

    fn done(&mut self, ui: &mut Ui, now: f64) {
        let ctx = ui.ctx().clone();
        let s = ctx.content_rect();
        let x = s.left() + LEFT;
        let since = self.since;
        let mut y = s.top() + 128.0;
        check_mark(ui, egui::pos2(x + 34.0, y + 34.0), 34.0, ((now - since) as f32 / 0.9).min(1.0));
        y += 96.0;
        let a = fx(now, since, 2);
        caps_text(ui, egui::pos2(x, y + a.1), "ГОТОВО", a.0);
        y += 22.0;
        let a = fx(now, since, 3);
        let title = if self.installed.is_some() { "Muse обновлён" } else { "Muse на месте" };
        let r = text(ui, egui::pos2(x - 3.0, y + a.1), title, font(56.0, 800), TEXT.gamma_multiply(a.0), -2.0, f32::INFINITY);
        y = r.bottom() + 8.0;
        let a = fx(now, since, 4);
        let mut sub = String::from("Ярлык — в «Пуске»");
        if self.opts.desktop {
            sub.push_str(" и на рабочем столе");
        }
        sub.push('.');
        if self.installed.is_some() {
            sub.push_str(" Любимое, плейлисты и настройки — на месте.");
        } else {
            sub.push_str(" Плейлисты с телефона переносятся файлами .muse.");
        }
        let r = text(ui, egui::pos2(x, y + a.1), &sub, font(16.0, 400), DIM.gamma_multiply(a.0), 0.0, COL);
        y = r.bottom() + 36.0;
        let a = fx(now, since, 5);
        let open = pill(ui, "open", Rect::from_min_size(egui::pos2(x, y + a.1), Vec2::new(196.0, 56.0)), "Открыть Muse", Kind::Primary, a.0);
        let close = pill(ui, "close", Rect::from_min_size(egui::pos2(x + 210.0, y + a.1), Vec2::new(130.0, 56.0)), "Закрыть", Kind::Secondary, a.0);
        if open.clicked() || ui.input(|i| i.key_pressed(egui::Key::Enter)) {
            install::launch(&self.opts.dir);
            ctx.send_viewport_cmd(ViewportCommand::Close);
        } else if close.clicked() || ui.input(|i| i.key_pressed(egui::Key::Escape)) {
            ctx.send_viewport_cmd(ViewportCommand::Close);
        }
    }

    fn failed(&mut self, ui: &mut Ui, now: f64, e: &str) {
        let ctx = ui.ctx().clone();
        let s = ctx.content_rect();
        let x = s.left() + LEFT;
        let since = self.since;
        let mut y = s.top() + 170.0;
        let a = fx(now, since, 0);
        caps_text(ui, egui::pos2(x, y + a.1), "ЧТО-ТО ПОШЛО НЕ ТАК", a.0);
        y += 22.0;
        let a = fx(now, since, 1);
        let r = text(ui, egui::pos2(x - 3.0, y + a.1), "Не вышло", font(56.0, 800), TEXT.gamma_multiply(a.0), -2.0, f32::INFINITY);
        y = r.bottom() + 8.0;
        let a = fx(now, since, 2);
        let r = text(ui, egui::pos2(x, y + a.1), e, font(15.0, 400), theme::BAD.gamma_multiply(a.0), 0.0, COL);
        y = r.bottom() + 36.0;
        let a = fx(now, since, 3);
        let again = pill(ui, "again", Rect::from_min_size(egui::pos2(x, y + a.1), Vec2::new(170.0, 54.0)), "Ещё раз", Kind::Primary, a.0);
        let close = pill(ui, "close", Rect::from_min_size(egui::pos2(x + 184.0, y + a.1), Vec2::new(130.0, 54.0)), "Закрыть", Kind::Secondary, a.0);
        if again.clicked() {
            self.start(&ctx);
        } else if close.clicked() {
            ctx.send_viewport_cmd(ViewportCommand::Close);
        }
    }

    fn ask(&mut self, ui: &mut Ui, now: f64) {
        let ctx = ui.ctx().clone();
        let s = ctx.content_rect();
        let x = s.left() + LEFT;
        let since = self.since;
        let mut y = s.top() + 140.0;
        let a = fx(now, since, 0);
        let caps = match &self.installed {
            Some(i) if !i.version.is_empty() => format!("УДАЛЕНИЕ · ВЕРСИЯ {}", short(&i.version)),
            _ => "УДАЛЕНИЕ".to_string(),
        };
        caps_text(ui, egui::pos2(x, y + a.1), &caps, a.0);
        y += 22.0;
        let a = fx(now, since, 1);
        let r = text(ui, egui::pos2(x - 3.0, y + a.1), "Удалить Muse?", font(58.0, 800), TEXT.gamma_multiply(a.0), -2.2, f32::INFINITY);
        y = r.bottom() + 8.0;
        let a = fx(now, since, 2);
        let r = text(ui, egui::pos2(x, y + a.1), "Уйдут программа, ярлыки в «Пуске» и на рабочем столе и привязка файлов.", font(16.0, 400), DIM.gamma_multiply(a.0), 0.0, COL);
        y = r.bottom() + 24.0;
        let a = fx(now, since, 3);
        toggle(ui, "wipe", Rect::from_min_size(egui::pos2(x, y + a.1), Vec2::new(COL, 62.0)), "Стереть и медиатеку", "Любимое, плейлисты, история и настройки. Без возврата", &mut self.wipe, a.0);
        y += 62.0 + 34.0;
        let a = fx(now, since, 4);
        let del = pill(ui, "del", Rect::from_min_size(egui::pos2(x, y + a.1), Vec2::new(170.0, 56.0)), "Удалить", Kind::Danger, a.0);
        let keep = pill(ui, "keep", Rect::from_min_size(egui::pos2(x + 184.0, y + a.1), Vec2::new(140.0, 56.0)), "Оставить", Kind::Secondary, a.0);
        if del.clicked() {
            self.start(&ctx);
        } else if keep.clicked() || ui.input(|i| i.key_pressed(egui::Key::Escape)) {
            ctx.send_viewport_cmd(ViewportCommand::Close);
        }
    }

    fn gone(&mut self, ui: &mut Ui, now: f64) {
        let ctx = ui.ctx().clone();
        let s = ctx.content_rect();
        let x = s.left() + LEFT;
        let since = self.since;
        let mut y = s.top() + 180.0;
        let a = fx(now, since, 0);
        caps_text(ui, egui::pos2(x, y + a.1), "ГОТОВО", a.0);
        y += 22.0;
        let a = fx(now, since, 1);
        let r = text(ui, egui::pos2(x - 3.0, y + a.1), "Muse удалён", font(58.0, 800), TEXT.gamma_multiply(a.0), -2.2, f32::INFINITY);
        y = r.bottom() + 8.0;
        let a = fx(now, since, 2);
        let sub = if self.wipe { "Медиатека стёрта вместе с ним. Чисто, как будто и не было." } else { "Медиатека осталась и вернётся, если поставить Muse снова. Возвращайся." };
        let r = text(ui, egui::pos2(x, y + a.1), sub, font(16.0, 400), DIM.gamma_multiply(a.0), 0.0, COL);
        y = r.bottom() + 36.0;
        let a = fx(now, since, 3);
        if pill(ui, "bye", Rect::from_min_size(egui::pos2(x, y + a.1), Vec2::new(150.0, 56.0)), "Закрыть", Kind::Primary, a.0).clicked() || ui.input(|i| i.key_pressed(egui::Key::Enter) || i.key_pressed(egui::Key::Escape)) {
            ctx.send_viewport_cmd(ViewportCommand::Close);
        }
    }

    fn window_buttons(&mut self, ui: &mut Ui) {
        let ctx = ui.ctx().clone();
        let s = ctx.content_rect();
        let busy = self.page == Page::Working;
        for (k, c) in [(0, egui::pos2(s.right() - 66.0, s.top() + 32.0)), (1, egui::pos2(s.right() - 28.0, s.top() + 32.0))] {
            let rect = Rect::from_center_size(c, Vec2::splat(32.0));
            let r = ui.interact(rect, Id::new(("win", k)), Sense::click());
            let off = k == 1 && busy;
            let h = ctx.animate_bool_with_time(r.id.with("h"), r.hovered() && !off, 0.15);
            let p = ui.painter();
            let bg = if k == 1 { lerp(Color32::from_rgba_premultiplied(16, 16, 18, 210), Color32::from_rgb(232, 60, 60), h) } else { lerp(Color32::from_rgba_premultiplied(16, 16, 18, 210), Color32::from_gray(44), h) };
            p.circle_filled(c, 15.0, bg);
            p.circle_stroke(c, 15.0, Stroke::new(1.0, Color32::from_white_alpha(18 + (20.0 * h) as u8)));
            let col = if off { Color32::from_gray(70) } else { lerp(Color32::from_gray(170), TEXT, h) };
            let st = Stroke::new(1.5, col);
            if k == 0 {
                p.line_segment([c - Vec2::new(5.0, 0.0), c + Vec2::new(5.0, 0.0)], st);
            } else {
                p.line_segment([c - Vec2::splat(4.5), c + Vec2::splat(4.5)], st);
                p.line_segment([c + Vec2::new(-4.5, 4.5), c + Vec2::new(4.5, -4.5)], st);
            }
            let r = if off { r.on_hover_text("Подожди пару секунд — Muse ставится") } else { r.on_hover_cursor(CursorIcon::PointingHand) };
            if r.clicked() && !off {
                ctx.send_viewport_cmd(if k == 0 { ViewportCommand::Minimized(true) } else { ViewportCommand::Close });
            }
        }
    }
}

// Little pieces.

fn ease(t: f32) -> f32 {
    1.0 - (1.0 - t.clamp(0.0, 1.0)).powi(3)
}

/// The n-th item of a page: how far it has come in (opacity, drop).
fn fx(now: f64, since: f64, i: usize) -> (f32, f32) {
    let t = (((now - since) as f32) - 0.15 - i as f32 * 0.07) / 0.6;
    let e = ease(t.max(0.0));
    (e, (1.0 - e) * 20.0)
}

fn short(v: &str) -> String {
    // 1.0.0 reads as 1.0.
    v.strip_suffix(".0").filter(|s| s.matches('.').count() == 1).unwrap_or(v).to_string()
}

fn lerp(a: Color32, b: Color32, t: f32) -> Color32 {
    let t = t.clamp(0.0, 1.0);
    let m = |x: u8, y: u8| (x as f32 + (y as f32 - x as f32) * t).round() as u8;
    Color32::from_rgba_premultiplied(m(a.r(), b.r()), m(a.g(), b.g()), m(a.b(), b.b()), m(a.a(), b.a()))
}

fn text(ui: &Ui, pos: Pos2, s: &str, f: FontId, color: Color32, spacing: f32, wrap: f32) -> Rect {
    let mut job = theme::job(s, f, color, spacing);
    job.wrap.max_width = wrap;
    let g = ui.painter().layout_job(job);
    let r = Rect::from_min_size(pos, g.size());
    ui.painter().galley(pos, g, color);
    r
}

fn caps_text(ui: &Ui, pos: Pos2, s: &str, a: f32) {
    text(ui, pos, s, font(12.0, 700), Color32::from_white_alpha(170).gamma_multiply(a), 2.4, f32::INFINITY);
}

fn elide(ui: &Ui, s: &str, f: &FontId, width: f32) -> String {
    let fits = |t: &str| ui.painter().layout_no_wrap(t.to_string(), f.clone(), TEXT).size().x <= width;
    if fits(s) {
        return s.to_string();
    }
    let chars: Vec<char> = s.chars().collect();
    // Paths lose their middle, so the drive and the folder stay.
    let (mut lo, mut hi) = (0usize, chars.len());
    while lo < hi {
        let mid = (lo + hi).div_ceil(2);
        let keep = mid;
        let head: String = chars[..keep / 3].iter().collect();
        let tail: String = chars[chars.len() - (keep - keep / 3)..].iter().collect();
        if fits(&format!("{head}…{tail}")) {
            lo = mid;
        } else {
            hi = mid - 1;
        }
    }
    let head: String = chars[..lo / 3].iter().collect();
    let tail: String = chars[chars.len() - (lo - lo / 3)..].iter().collect();
    format!("{head}…{tail}")
}

fn hgradient(p: &egui::Painter, r: Rect, left: Color32, right: Color32) {
    let mut m = egui::Mesh::default();
    m.colored_vertex(r.left_top(), left);
    m.colored_vertex(r.right_top(), right);
    m.colored_vertex(r.right_bottom(), right);
    m.colored_vertex(r.left_bottom(), left);
    m.add_triangle(0, 1, 2);
    m.add_triangle(0, 2, 3);
    p.add(egui::Shape::mesh(m));
    // Everything left of the shade is plain black.
    p.rect_filled(Rect::from_min_max(egui::pos2(r.left() - 2000.0, r.top()), egui::pos2(r.left(), r.bottom())), CornerRadius::ZERO, left);
}

#[derive(Clone, Copy, PartialEq)]
enum Kind {
    Primary,
    Secondary,
    Danger,
}

fn pill(ui: &mut Ui, id: &str, rect: Rect, label: &str, kind: Kind, a: f32) -> egui::Response {
    let r = ui.interact(rect, Id::new(("pill", id)), Sense::click());
    if a < 0.05 {
        return r;
    }
    let ctx = ui.ctx().clone();
    let h = ctx.animate_bool_with_time(r.id.with("h"), r.hovered(), 0.16);
    let down = ctx.animate_bool_with_time(r.id.with("d"), r.is_pointer_button_down_on(), 0.08);
    let s = 1.0 + 0.025 * h - 0.05 * down;
    let rr = Rect::from_center_size(rect.center(), rect.size() * s);
    let p = ui.painter();
    let radius = CornerRadius::same((rect.height() / 2.0) as u8);
    let (fill, fg) = match kind {
        Kind::Primary => (lerp(Color32::from_gray(238), Color32::WHITE, h), Color32::BLACK),
        Kind::Secondary => (Color32::from_white_alpha((16.0 + 16.0 * h) as u8), TEXT),
        Kind::Danger => (lerp(Color32::from_rgb(226, 58, 58), Color32::from_rgb(246, 82, 82), h), TEXT),
    };
    if kind != Kind::Secondary {
        // A soft glow under the main button.
        let glow = if kind == Kind::Danger { Color32::from_rgba_unmultiplied(255, 60, 60, (40.0 * h * a) as u8) } else { Color32::from_white_alpha((26.0 * h * a) as u8) };
        p.add(egui::Shadow { offset: [0, 10], blur: 34, spread: 0, color: glow }.as_shape(rr, radius));
    }
    p.rect_filled(rr, radius, fill.gamma_multiply(a));
    if kind == Kind::Secondary {
        p.rect_stroke(rr, radius, Stroke::new(1.0, Color32::from_white_alpha((22.0 + 20.0 * h) as u8).gamma_multiply(a)), egui::StrokeKind::Inside);
    }
    p.text(rr.center(), Align2::CENTER_CENTER, label, font(15.5 * s, 700), fg.gamma_multiply(a));
    r.on_hover_cursor(CursorIcon::PointingHand)
}

fn toggle(ui: &mut Ui, id: &str, rect: Rect, title: &str, sub: &str, on: &mut bool, a: f32) {
    let r = ui.interact(rect, Id::new(("toggle", id)), Sense::click());
    let ctx = ui.ctx().clone();
    let h = ctx.animate_bool_with_time(r.id.with("h"), r.hovered(), 0.15);
    let k = ctx.animate_bool_with_time_and_easing(r.id.with("k"), *on, 0.28, egui::emath::easing::cubic_out);
    let p = ui.painter();
    p.rect_filled(rect, CornerRadius::same(18), Color32::from_white_alpha((7.0 + 7.0 * h) as u8).gamma_multiply(a));
    p.text(egui::pos2(rect.left() + 20.0, rect.center().y - 9.0), Align2::LEFT_CENTER, title, font(15.0, 600), TEXT.gamma_multiply(a));
    p.text(egui::pos2(rect.left() + 20.0, rect.center().y + 11.0), Align2::LEFT_CENTER, sub, font(12.0, 400), DIM.gamma_multiply(a));
    let track = Rect::from_center_size(egui::pos2(rect.right() - 42.0, rect.center().y), Vec2::new(46.0, 28.0));
    p.rect_filled(track, CornerRadius::same(14), lerp(Color32::from_white_alpha(38), Color32::WHITE, k).gamma_multiply(a));
    let kx = track.left() + 14.0 + (track.width() - 28.0) * k;
    let stretch = 1.0 + 0.25 * (1.0 - (2.0 * k - 1.0).abs());
    p.add(egui::Shape::rect_filled(Rect::from_center_size(egui::pos2(kx, track.center().y), Vec2::new(22.0 * stretch, 22.0)), CornerRadius::same(11), lerp(Color32::WHITE, Color32::BLACK, k).gamma_multiply(a)));
    if r.on_hover_cursor(CursorIcon::PointingHand).clicked() {
        *on = !*on;
    }
}

/// A circle that draws itself, then a tick.
fn check_mark(ui: &Ui, c: Pos2, r: f32, t: f32) {
    let p = ui.painter();
    let ring = ease((t / 0.6).min(1.0));
    let tick = ease(((t - 0.45) / 0.55).clamp(0.0, 1.0));
    p.circle_filled(c, r * (0.6 + 0.4 * ring), Color32::from_white_alpha((235.0 * tick) as u8));
    let n = 64;
    let pts: Vec<Pos2> = (0..=n).map(|i| c + Vec2::angled(-std::f32::consts::FRAC_PI_2 + i as f32 / n as f32 * ring * std::f32::consts::TAU) * r).collect();
    p.add(egui::Shape::line(pts, Stroke::new(2.5, TEXT)));
    if tick > 0.0 {
        let a = c + Vec2::new(-r * 0.36, r * 0.02);
        let b = c + Vec2::new(-r * 0.08, r * 0.30);
        let e = c + Vec2::new(r * 0.40, -r * 0.28);
        let first = (tick / 0.4).min(1.0);
        let mut line = vec![a, a + (b - a) * first];
        if tick > 0.4 {
            line.push(b + (e - b) * ((tick - 0.4) / 0.6));
        }
        p.add(egui::Shape::line(line, Stroke::new(4.0, Color32::BLACK)));
    }
}
