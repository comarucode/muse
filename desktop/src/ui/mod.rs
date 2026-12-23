//! The window: a sidebar on the left, pages in the middle, the queue or
//! the words on the right, the player along the bottom.

mod art;
#[allow(deprecated)]
mod chrome;
#[allow(deprecated)]
mod cursor;
#[allow(deprecated)]
mod bar;
mod images;
mod media;
#[allow(deprecated)]
mod pages;
#[allow(deprecated)]
mod planet;
pub mod theme;
#[allow(deprecated)]
mod widgets;

use std::collections::{HashMap, HashSet};
use std::sync::mpsc::{self, Receiver, Sender};
use std::thread;
use std::time::{Duration, Instant};

use egui::{Color32, Key, Modifiers};
use serde::{Deserialize, Serialize};

use crate::audio::eq::Tone;
use crate::library::{self, Library};
use crate::model::Track;
use crate::net::Res;
use crate::player::{News, Player, Session};
use crate::sources::{self, links, lyrics::Lyrics, musefile, Source};
use crate::store;
use images::Images;
use widgets::Act;

#[derive(Serialize, Deserialize, Clone)]
#[serde(default)]
pub struct Settings {
    pub volume: f32,
    pub muted: bool,
    pub tone: Tone,
    pub custom: [f32; 5],
    pub device: Option<String>,
    pub accent: u32,
    pub shuffle: bool,
    pub repeat: crate::player::Repeat,
    pub panel: Panel,
    pub lyrics_size: f32,
    pub enabled_sources: SourcePick,
    pub source: SourcePick,
    /// Which body the planet is, as on the phone (0 Saturn … 6 Dust).
    pub planet: usize,
    pub backdrop: Backdrop,
    /// Full screen, or a window.
    pub fullscreen: bool,
    /// The words beside the cover in the big player.
    pub np_lyrics: bool,
}

/// What is behind the big player.
#[derive(Serialize, Deserialize, Clone, Copy, PartialEq, Eq, Default)]
pub enum Backdrop {
    #[default]
    Glow,
    Planet,
    Plain,
}

impl Default for Settings {
    fn default() -> Self {
        Settings {
            volume: 0.8,
            muted: false,
            tone: Tone::Flat,
            custom: [0.0; 5],
            device: None,
            accent: 0xFFFFFF,
            shuffle: false,
            repeat: Default::default(),
            panel: Panel::Queue,
            lyrics_size: 22.0,
            enabled_sources: SourcePick::All,
            source: SourcePick::All,
            planet: 0,
            backdrop: Backdrop::Glow,
            fullscreen: true,
            np_lyrics: true,
        }
    }
}

#[derive(Serialize, Deserialize, Clone, Copy, PartialEq, Eq, Default)]
pub enum SourcePick {
    #[default]
    All,
    YouTube,
    SoundCloud,
}

impl SourcePick {
    fn source(self) -> Source {
        match self {
            SourcePick::All => Source::All,
            SourcePick::YouTube => Source::YouTube,
            SourcePick::SoundCloud => Source::SoundCloud,
        }
    }
}

#[derive(Serialize, Deserialize, Clone, Copy, PartialEq, Eq, Default)]
pub enum Panel {
    None,
    #[default]
    Queue,
    Lyrics,
}

#[derive(Clone, PartialEq)]
pub enum Page {
    Home,
    Search,
    Liked,
    Playlist(u64),
    Local,
    History,
    /// An artist or an album from a service: (key, title).
    View(String, String),
    Import,
    Settings,
    Playing,
}

pub enum Msg {
    Search { seq: u64, result: Res<Vec<Track>> },
    Trending(Res<Vec<Track>>),
    Lyrics { id: i64, result: Res<Lyrics> },
    View { key: String, result: Res<(String, Option<String>, Vec<Track>)> },
    ImportOpened { gen: u64, result: Res<links::List> },
    ImportFound { gen: u64, i: usize, found: Option<Track> },
    Wave(Res<Vec<Track>>),
    Files(Vec<Track>, bool),
    Toast(String),
    /// Files from a second start of Muse.
    Opened(Vec<std::path::PathBuf>),
}

#[derive(Clone)]
pub enum LyricsState {
    Loading,
    Ready(Lyrics),
    Failed(String),
}

pub struct ViewState {
    pub key: String,
    pub title: String,
    pub art: Option<String>,
    pub tracks: Vec<Track>,
    pub loading: bool,
    pub error: Option<String>,
}

pub enum Found {
    Looking,
    Yes(Track),
    No,
}

pub struct Import {
    pub gen: u64,
    pub link: String,
    pub opening: bool,
    pub error: Option<String>,
    pub list: Option<std::sync::Arc<links::List>>,
    pub found: Vec<Found>,
    pub skip: HashSet<usize>,
    pub target: ImportTarget,
    pub name: String,
}

#[derive(Clone, Copy, PartialEq)]
pub enum ImportTarget {
    New,
    Liked,
    Existing(u64),
}

pub enum Dialog {
    NewPlaylist { name: String, tracks: Vec<Track> },
    Rename { id: u64, name: String },
    Delete { id: u64 },
}

pub struct App {
    pub lib: Library,
    pub player: Player,
    pub settings: Settings,
    pub page: Page,
    back: Vec<Page>,
    /// When the page on screen appeared, for its entrance.
    pub page_since: f64,
    shown: Option<Page>,
    pub planet: planet::Shared,
    pub orbs: HashMap<&'static str, planet::Motion>,
    cursor: cursor::Cursor,
    /// When the right panel last changed what it shows.
    pub panel_since: f64,
    pub shown_panel: Panel,
    /// How long the sleep timer was set for, to draw what is left of it.
    pub sleep_total: Option<Duration>,
    pub images: Images,
    media: Option<media::Media>,
    /// The current cover's colour, eased from song to song.
    glow: [f32; 3],
    tx: Sender<Msg>,
    rx: Receiver<Msg>,
    ctx: egui::Context,
    pub query: String,
    pub source: SourcePick,
    pub results: Vec<Track>,
    pub searching: bool,
    pub search_error: Option<String>,
    search_seq: u64,
    searched: String,
    pub focus_search: u8,
    pub trending: Vec<Track>,
    pub trending_error: Option<String>,
    pub lyrics: HashMap<i64, LyricsState>,
    pub view: Option<ViewState>,
    pub import: Import,
    pub toasts: Vec<(String, Instant)>,
    pub dialog: Option<Dialog>,
    pub devices: Vec<String>,
    pub wave_loading: bool,
    last_save: Instant,
    pub lyrics_follow: bool,
    pub lyrics_scrolled: Option<Instant>,
}

impl App {
    pub fn new(cc: &eframe::CreationContext, listener: Option<std::net::TcpListener>) -> App {
        let ctx = cc.egui_ctx.clone();
        theme::install(&ctx);
        let settings: Settings = store::read_as("settings").unwrap_or_default();
        sources::set_enabled(settings.enabled_sources.source());
        theme::set_accent(settings.accent);
        let mut player = Player::new(settings.device.clone());
        player.set_ctx(ctx.clone());
        player.shuffle = settings.shuffle;
        player.repeat = settings.repeat;
        player.engine.set_volume(if settings.muted { 0.0 } else { settings.volume });
        player.engine.set_eq(settings.tone.bands(&settings.custom));
        if let Some(s) = store::read_as::<Session>("session") {
            player.restore(s);
        }
        let (tx, rx) = mpsc::channel();
        let mut app = App {
            lib: Library::load(),
            player,
            source: settings.source,
            settings,
            page: Page::Home,
            back: vec![],
            page_since: 0.0,
            shown: None,
            planet: planet::Shared::default(),
            orbs: HashMap::new(),
            cursor: cursor::Cursor::default(),
            panel_since: 0.0,
            shown_panel: Panel::None,
            sleep_total: None,
            images: Images::new(ctx.clone()),
            media: media::Media::new(cc),
            glow: [40.0, 40.0, 48.0],
            tx,
            rx,
            ctx: ctx.clone(),
            query: String::new(),
            results: vec![],
            searching: false,
            search_error: None,
            search_seq: 0,
            searched: String::new(),
            focus_search: 0,
            trending: store::read_as("trending").unwrap_or_default(),
            trending_error: None,
            lyrics: HashMap::new(),
            view: None,
            import: Import { gen: 0, link: String::new(), opening: false, error: None, list: None, found: vec![], skip: HashSet::new(), target: ImportTarget::New, name: String::new() },
            toasts: vec![],
            dialog: None,
            devices: crate::audio::engine::devices(),
            wave_loading: false,
            last_save: Instant::now(),
            lyrics_follow: true,
            lyrics_scrolled: None,
        };
        app.load_trending();
        if let Some(l) = listener {
            let tx = app.tx.clone();
            let ctx = cc.egui_ctx.clone();
            crate::single::listen(l, move |files| {
                let _ = tx.send(Msg::Opened(files));
                ctx.request_repaint();
            });
        }
        // Files given on the command line (opened from Explorer).
        let files: Vec<std::path::PathBuf> = std::env::args().skip(1).filter(|a| !a.starts_with("--")).map(Into::into).collect();
        if !files.is_empty() {
            app.open_paths(files);
        }
        app
    }

    fn spawn(&self, f: impl FnOnce() -> Msg + Send + 'static) {
        let tx = self.tx.clone();
        let ctx = self.ctx.clone();
        thread::spawn(move || {
            let _ = tx.send(f());
            ctx.request_repaint();
        });
    }

    pub fn toast(&mut self, s: impl Into<String>) {
        self.toasts.push((s.into(), Instant::now()));
    }

    pub fn go(&mut self, p: Page) {
        if self.page != p {
            let old = std::mem::replace(&mut self.page, p);
            self.back.push(old);
            if self.back.len() > 50 {
                self.back.remove(0);
            }
        }
    }

    pub fn go_back(&mut self) {
        if let Some(p) = self.back.pop() {
            self.page = p;
        }
    }

    pub fn can_go_back(&self) -> bool {
        !self.back.is_empty()
    }

    pub fn load_trending(&mut self) {
        self.trending_error = None;
        self.spawn(|| Msg::Trending(sources::sc::trending()));
    }

    pub fn search(&mut self) {
        let q = self.query.trim().to_string();
        if q.is_empty() {
            return;
        }
        self.search_seq += 1;
        let seq = self.search_seq;
        self.searching = true;
        self.search_error = None;
        self.searched = format!("{q}\u{0}{}", self.source as u8);
        let src = self.source.source();
        self.settings.source = self.source;
        self.spawn(move || Msg::Search { seq, result: sources::search(&q, src) });
    }

    /// Searches when the words or the service changed since the last time.
    pub fn search_if_new(&mut self) {
        let key = format!("{}\u{0}{}", self.query.trim(), self.source as u8);
        if key != self.searched && !self.query.trim().is_empty() {
            self.search();
        }
    }

    pub fn want_lyrics(&mut self, t: &Track) {
        if self.lyrics.contains_key(&t.id) {
            return;
        }
        self.lyrics.insert(t.id, LyricsState::Loading);
        let t = t.clone();
        self.spawn(move || Msg::Lyrics { id: t.id, result: sources::lyrics::find(&t) });
    }

    pub fn open_view(&mut self, key: String, title: String) {
        self.view = Some(ViewState { key: key.clone(), title: title.clone(), art: None, tracks: vec![], loading: true, error: None });
        self.go(Page::View(key.clone(), title));
        self.spawn(move || {
            let result = if let Some(id) = key.strip_prefix("yt:") {
                sources::yt::artist(id)
            } else if let Some(id) = key.strip_prefix("sc:") {
                sources::sc::user_tracks(id).map(|l| (String::new(), l.first().and_then(|t| t.art.clone()), l))
            } else if key.starts_with("MPRE") {
                sources::yt::album(&key)
            } else {
                Err("не знаю, где это искать".into())
            };
            Msg::View { key, result }
        });
    }

    pub fn start_wave(&mut self) {
        if self.wave_loading {
            return;
        }
        self.wave_loading = true;
        // Seeds: liked songs and songs listened to, the newest weigh more.
        let mut seeds: Vec<Track> = self.lib.liked.iter().take(30).cloned().collect();
        seeds.extend(self.lib.history.iter().take(30).cloned());
        seeds.extend(self.trending.iter().take(5).cloned());
        let known: HashSet<i64> = self.lib.liked.iter().chain(self.lib.history.iter().take(80)).map(|t| t.id).collect();
        let skipped: HashSet<i64> = self.lib.skipped.iter().cloned().collect();
        let favourite: Vec<Track> = self.lib.liked.iter().take(40).cloned().collect();
        self.spawn(move || Msg::Wave(wave(seeds, known, skipped, favourite)));
    }

    pub fn open_paths(&mut self, paths: Vec<std::path::PathBuf>) {
        let mut audio = vec![];
        for p in paths {
            let ext = p.extension().and_then(|e| e.to_str()).unwrap_or("").to_lowercase();
            if ext == musefile::EXT || ext == "dotifyplaylist" || ext == "json" {
                match std::fs::read_to_string(&p) {
                    Ok(text) if text.len() < 16 * 1024 * 1024 => {
                        let r = musefile::read(&text);
                        self.import.gen += 1;
                        let gen = self.import.gen;
                        self.show_import(gen, r);
                        self.go(Page::Import);
                    }
                    Ok(_) => self.toast("Файл слишком большой для плейлиста"),
                    Err(e) => self.toast(format!("Не открылся: {e}")),
                }
            } else if p.is_dir() {
                audio.push(p);
            } else {
                audio.push(p);
            }
        }
        if !audio.is_empty() {
            self.add_files(audio, true);
        }
    }

    pub fn add_files(&mut self, paths: Vec<std::path::PathBuf>, play: bool) {
        self.spawn(move || {
            let mut out = vec![];
            let mut stack = paths;
            while let Some(p) = stack.pop() {
                if p.is_dir() {
                    if let Ok(rd) = std::fs::read_dir(&p) {
                        let mut kids: Vec<_> = rd.filter_map(|e| e.ok().map(|e| e.path())).collect();
                        kids.sort();
                        kids.reverse();
                        stack.extend(kids);
                    }
                } else if let Some(t) = library::track_from_file(&p) {
                    out.push(t);
                }
                if out.len() > 5000 {
                    break;
                }
            }
            Msg::Files(out, play)
        });
    }

    pub fn import_link(&mut self) {
        let text = self.import.link.trim().to_string();
        let Some(link) = links::parse(&text) else {
            self.import.error = Some("Это не ссылка на Яндекс Музыку или Spotify".into());
            return;
        };
        self.import.gen += 1;
        let gen = self.import.gen;
        self.import.opening = true;
        self.import.error = None;
        self.import.list = None;
        self.spawn(move || Msg::ImportOpened { gen, result: links::open(&link) });
    }

    fn show_import(&mut self, gen: u64, result: Res<links::List>) {
        if gen != self.import.gen {
            return;
        }
        self.import.opening = false;
        match result {
            Err(e) => self.import.error = Some(e),
            Ok(list) => {
                self.import.name = list.title.clone();
                self.import.skip.clear();
                self.import.target = ImportTarget::New;
                self.import.found = list.rows.iter().map(|_| Found::Looking).collect();
                // Six at a time: fast, and the services do not mind.
                let rows = list.rows.clone();
                let tx = self.tx.clone();
                let ctx = self.ctx.clone();
                thread::spawn(move || {
                    let work = std::sync::Arc::new(std::sync::Mutex::new((0..rows.len()).rev().collect::<Vec<_>>()));
                    let rows = std::sync::Arc::new(rows);
                    let mut hs = vec![];
                    for _ in 0..6 {
                        let (work, rows, tx, ctx) = (work.clone(), rows.clone(), tx.clone(), ctx.clone());
                        hs.push(thread::spawn(move || loop {
                            let Some(i) = work.lock().unwrap().pop() else { return };
                            let found = links::find(&rows[i]);
                            if tx.send(Msg::ImportFound { gen, i, found }).is_err() {
                                return;
                            }
                            ctx.request_repaint();
                        }));
                    }
                    for h in hs {
                        let _ = h.join();
                    }
                });
                self.import.list = Some(std::sync::Arc::new(list));
                self.import.error = None;
            }
        }
    }

    pub fn import_commit(&mut self) {
        let tracks: Vec<Track> = self
            .import
            .found
            .iter()
            .enumerate()
            .filter(|(i, _)| !self.import.skip.contains(i))
            .filter_map(|(_, f)| if let Found::Yes(t) = f { Some(t.clone()) } else { None })
            .collect();
        if tracks.is_empty() {
            self.toast("Нечего добавлять");
            return;
        }
        let n = tracks.len();
        match self.import.target {
            ImportTarget::New => {
                let id = self.lib.new_playlist(&self.import.name.clone(), tracks);
                self.toast(format!("Плейлист готов: {}", pages::songs(n)));
                self.page = Page::Playlist(id);
            }
            ImportTarget::Liked => {
                let added = self.lib.like_all(&tracks);
                self.toast(format!("В любимом +{added}"));
                self.page = Page::Liked;
            }
            ImportTarget::Existing(id) => {
                let added = self.lib.add_to(id, &tracks);
                self.toast(format!("Добавлено: {added}"));
                self.page = Page::Playlist(id);
            }
        }
        self.import.list = None;
        self.import.found.clear();
        self.import.link.clear();
    }

    pub fn export(&mut self, title: &str, tracks: &[Track]) {
        let name = musefile::file_name(title);
        let text = musefile::encode(title, tracks);
        let picked = rfd::FileDialog::new().set_file_name(&name).add_filter("Плейлист Muse", &[musefile::EXT]).save_file();
        if let Some(path) = picked {
            match std::fs::write(&path, text) {
                Ok(()) => self.toast(format!("Сохранено: {}", path.file_name().map(|n| n.to_string_lossy().to_string()).unwrap_or_default())),
                Err(e) => self.toast(format!("Не сохранилось: {e}")),
            }
        }
    }

    pub fn act(&mut self, a: Act) {
        match a {
            Act::Play(list, i) => self.player.play_list(list, i),
            Act::PlayNext(t) => {
                self.toast(format!("Следующей: {}", t.title));
                self.player.play_next(t);
            }
            Act::Enqueue(ts) => {
                let n = ts.len();
                self.player.enqueue(ts);
                self.toast(if n == 1 { "В очереди".to_string() } else { format!("В очереди +{n}") });
            }
            Act::Like(t) => {
                let on = self.lib.toggle_like(&t);
                self.toast(if on { "В любимом" } else { "Убрано из любимого" });
            }
            Act::AddTo(id, ts) => {
                let n = self.lib.add_to(id, &ts);
                let name = self.lib.playlist(id).map(|p| p.title.clone()).unwrap_or_default();
                self.toast(if n == 0 { format!("Уже есть в «{name}»") } else { format!("Добавлено в «{name}»") });
            }
            Act::NewPlaylist(ts) => self.dialog = Some(Dialog::NewPlaylist { name: String::new(), tracks: ts }),
            Act::RemoveFrom(id, i) => {
                if let Some(p) = self.lib.playlist_mut(id) {
                    if i < p.tracks.len() {
                        p.tracks.remove(i);
                    }
                }
            }
            Act::MoveIn(id, from, to) => {
                if let Some(p) = self.lib.playlist_mut(id) {
                    if from < p.tracks.len() && to < p.tracks.len() {
                        let t = p.tracks.remove(from);
                        p.tracks.insert(to, t);
                    }
                }
            }
            Act::RemoveLocal(id) => {
                self.lib.local.retain(|t| t.id != id);
                self.lib.dirty = true;
            }
            Act::Artist(name, key) => self.open_view(key, name),
            Act::Album(id, name) => self.open_view(id, name),
            Act::CopyLink(t) => {
                let tx = self.tx.clone();
                let ctx = self.ctx.clone();
                thread::spawn(move || {
                    let msg = match sources::link_for(&t) {
                        Some(l) => {
                            ctx.copy_text(l);
                            "Ссылка скопирована".to_string()
                        }
                        None => "У этой песни нет ссылки".to_string(),
                    };
                    let _ = tx.send(Msg::Toast(msg));
                    ctx.request_repaint();
                });
            }
            Act::Radio(t) => {
                self.toast(format!("Радио по «{}»", t.title));
                let seed = t.clone();
                self.player.play_list(vec![t], 0);
                self.player.wave = true;
                let _ = seed;
            }
            Act::Jump(i) => self.player.jump(i),
            Act::Dequeue(i) => self.player.remove(i),
            Act::Toggle => self.player.toggle(),
        }
    }

    fn messages(&mut self) {
        while let Ok(m) = self.rx.try_recv() {
            match m {
                Msg::Search { seq, result } if seq == self.search_seq => {
                    self.searching = false;
                    match result {
                        Ok(r) => self.results = r,
                        Err(e) => {
                            self.search_error = Some(e);
                            self.results.clear();
                        }
                    }
                }
                Msg::Search { .. } => {}
                Msg::Trending(r) => match r {
                    Ok(t) if !t.is_empty() => {
                        store::write_as("trending", &t);
                        self.trending = t;
                    }
                    Ok(_) => {}
                    Err(e) => self.trending_error = Some(e),
                },
                Msg::Lyrics { id, result } => {
                    self.lyrics.insert(id, match result {
                        Ok(l) => LyricsState::Ready(l),
                        Err(e) => LyricsState::Failed(e),
                    });
                }
                Msg::View { key, result } => {
                    if let Some(v) = self.view.as_mut().filter(|v| v.key == key) {
                        v.loading = false;
                        match result {
                            Ok((title, art, tracks)) => {
                                if !title.is_empty() {
                                    v.title = title;
                                }
                                v.art = art.or_else(|| tracks.first().and_then(|t| t.art.clone()));
                                v.tracks = tracks;
                            }
                            Err(e) => v.error = Some(e),
                        }
                    }
                }
                Msg::ImportOpened { gen, result } => self.show_import(gen, result),
                Msg::ImportFound { gen, i, found } if gen == self.import.gen => {
                    if let Some(slot) = self.import.found.get_mut(i) {
                        *slot = match found {
                            Some(t) => Found::Yes(t),
                            None => Found::No,
                        };
                    }
                }
                Msg::ImportFound { .. } => {}
                Msg::Wave(r) => {
                    self.wave_loading = false;
                    match r {
                        Ok(list) if !list.is_empty() => {
                            self.player.start_wave(list);
                            self.toast("Muse Wave");
                        }
                        Ok(_) => self.toast("Волне не из чего собраться: лайкни пару песен"),
                        Err(e) => self.toast(format!("Волна не собралась: {e}")),
                    }
                }
                Msg::Files(list, play) => {
                    if list.is_empty() {
                        self.toast("Звуковых файлов не нашлось");
                        continue;
                    }
                    let n = list.len();
                    for t in list.iter().rev() {
                        self.lib.add_local(t.clone());
                    }
                    self.toast(format!("Мои файлы: +{n}"));
                    if play {
                        self.player.play_list(list, 0);
                    }
                }
                Msg::Toast(s) => self.toast(s),
                Msg::Opened(files) => {
                    self.ctx.send_viewport_cmd(egui::ViewportCommand::Minimized(false));
                    self.ctx.send_viewport_cmd(egui::ViewportCommand::Focus);
                    if !files.is_empty() {
                        self.open_paths(files);
                    }
                }
            }
        }
        for n in std::mem::take(&mut self.player.news) {
            match n {
                News::Started(_) => {}
                News::Listened(t) => self.lib.played(&t),
                News::Skipped(t) => self.lib.skip(&t),
                News::Stand(t, o) => {
                    self.toast(format!("«{}» не играет в {}: нашлась та же запись в {}", t.title, t.source(), o.source()));
                }
            }
        }
    }

    fn keys(&mut self, ctx: &egui::Context) {
        let typing = ctx.egui_wants_keyboard_input();
        let (space, ctrl_f, esc) = ctx.input(|i| (i.key_pressed(Key::Space), i.modifiers.command && i.key_pressed(Key::F), i.key_pressed(Key::Escape)));
        if ctrl_f {
            self.go(Page::Search);
            self.focus_search = 3;
        }
        if esc && !typing {
            if self.dialog.is_some() {
                self.dialog = None;
            } else {
                self.go_back();
            }
        }
        if typing {
            return;
        }
        if space {
            self.player.toggle();
        }
        let cmd = Modifiers::COMMAND;
        let shift = Modifiers::SHIFT;
        ctx.input_mut(|i| {
            if i.consume_key(cmd, Key::ArrowRight) {
                self.player.next();
            }
            if i.consume_key(cmd, Key::ArrowLeft) {
                self.player.previous();
            }
            if i.consume_key(shift, Key::ArrowRight) {
                let p = self.player.position();
                self.player.seek(p + 10.0);
            }
            if i.consume_key(shift, Key::ArrowLeft) {
                let p = self.player.position();
                self.player.seek(p - 10.0);
            }
            if i.consume_key(cmd, Key::ArrowUp) {
                self.settings.volume = (self.settings.volume + 0.05).min(1.0);
                self.settings.muted = false;
            }
            if i.consume_key(cmd, Key::ArrowDown) {
                self.settings.volume = (self.settings.volume - 0.05).max(0.0);
            }
            if i.consume_key(cmd, Key::L) {
                if let Some(t) = self.player.current().cloned() {
                    let on = self.lib.toggle_like(&t);
                    self.toasts.push((if on { "В любимом" } else { "Убрано из любимого" }.into(), Instant::now()));
                }
            }
            if i.consume_key(cmd, Key::S) {
                let on = !self.player.shuffle;
                self.player.set_shuffle(on);
            }
            if i.consume_key(cmd, Key::R) {
                self.player.cycle_repeat();
            }
            if i.consume_key(cmd, Key::T) {
                if self.page == Page::Playing {
                    self.settings.np_lyrics = !self.settings.np_lyrics;
                } else {
                    self.settings.panel = if self.settings.panel == Panel::Lyrics { Panel::None } else { Panel::Lyrics };
                }
            }
            if i.consume_key(cmd, Key::Q) {
                self.settings.panel = if self.settings.panel == Panel::Queue { Panel::None } else { Panel::Queue };
            }
        });
    }

    fn media_keys(&mut self) {
        use souvlaki::{MediaControlEvent as E, SeekDirection};
        let Some(m) = self.media.as_mut() else { return };
        for e in m.events() {
            match e {
                E::Play => {
                    if !self.player.playing() {
                        self.player.toggle();
                    }
                }
                E::Pause | E::Stop => {
                    if self.player.playing() {
                        self.player.toggle();
                    }
                }
                E::Toggle => self.player.toggle(),
                E::Next => self.player.next(),
                E::Previous => self.player.previous(),
                E::Seek(d) | E::SeekBy(d, _) => {
                    let p = self.player.position();
                    self.player.seek(if d == SeekDirection::Forward { p + 10.0 } else { p - 10.0 });
                }
                E::SetPosition(souvlaki::MediaPosition(at)) => self.player.seek(at.as_secs_f64()),
                E::Raise => {
                    self.ctx.send_viewport_cmd(egui::ViewportCommand::Minimized(false));
                    self.ctx.send_viewport_cmd(egui::ViewportCommand::Focus);
                }
                _ => {}
            }
        }
        let playing = self.player.playing();
        let (pos, len) = (self.player.position(), self.player.length());
        let t = self.player.current().cloned();
        if let Some(m) = self.media.as_mut() {
            m.show(t.as_ref(), playing, pos, len);
        }
    }

    /// The colour the interface glows with: the cover of what plays.
    pub fn glow(&self) -> Color32 {
        Color32::from_rgb(self.glow[0] as u8, self.glow[1] as u8, self.glow[2] as u8)
    }

    fn ease_glow(&mut self, ctx: &egui::Context) {
        let want = self
            .player
            .current()
            .and_then(|t| t.art.as_deref())
            .and_then(|a| self.images.tint(a))
            .unwrap_or(Color32::from_rgb(40, 40, 48));
        let want = [want.r() as f32, want.g() as f32, want.b() as f32];
        let dt = ctx.input(|i| i.stable_dt).min(0.1);
        let k = 1.0 - (-dt * 3.0).exp();
        let mut moving = false;
        for i in 0..3 {
            let d = want[i] - self.glow[i];
            if d.abs() > 0.5 {
                self.glow[i] += d * k;
                moving = true;
            } else {
                self.glow[i] = want[i];
            }
        }
        if moving {
            ctx.request_repaint();
        }
    }

    fn save(&mut self, force: bool) {
        if !force && self.last_save.elapsed() < Duration::from_secs(5) {
            return;
        }
        self.last_save = Instant::now();
        self.lib.save();
        self.settings.shuffle = self.player.shuffle;
        self.settings.repeat = self.player.repeat;
        store::write_as("settings", &self.settings);
        store::write_as("session", &self.player.session());
    }
}

/// Muse Wave: songs like the ones listened to and liked, new to the
/// listener, no more than two by one artist; every fifth a favourite.
fn wave(seeds: Vec<Track>, known: HashSet<i64>, skipped: HashSet<i64>, favourite: Vec<Track>) -> Res<Vec<Track>> {
    use rand::seq::SliceRandom;
    let mut rng = rand::rng();
    let mut seeds = seeds;
    seeds.dedup_by_key(|t| t.id);
    let mut pick: Vec<Track> = seeds.iter().take(10).cloned().collect();
    pick.shuffle(&mut rng);
    pick.truncate(4);
    if pick.is_empty() {
        return Ok(vec![]);
    }
    let (tx, rx) = mpsc::channel();
    for s in pick {
        let tx = tx.clone();
        thread::spawn(move || {
            let _ = tx.send(sources::related(&s));
        });
    }
    drop(tx);
    let mut lanes = vec![];
    let mut last_err = None;
    for r in rx {
        match r {
            Ok(l) => lanes.push(l),
            Err(e) => last_err = Some(e),
        }
    }
    if lanes.is_empty() {
        return Err(last_err.unwrap_or_else(|| "нет ответа".into()));
    }
    let mixed = sources::mix(&lanes);
    let mut per_artist: HashMap<String, usize> = HashMap::new();
    let mut out = vec![];
    let mut fav = favourite;
    fav.shuffle(&mut rng);
    let mut fav = fav.into_iter();
    for t in mixed {
        if known.contains(&t.id) || skipped.contains(&t.id) || t.locked {
            continue;
        }
        let a = crate::names::spelling(t.lead());
        let n = per_artist.entry(a.clone()).or_default();
        if *n >= 2 {
            continue;
        }
        // Not the same artist twice within three songs.
        if out.iter().rev().take(2).any(|x: &Track| crate::names::spelling(x.lead()) == a) {
            continue;
        }
        *n += 1;
        out.push(t);
        if out.len() % 5 == 4 {
            if let Some(f) = fav.next() {
                out.push(f);
            }
        }
        if out.len() >= 40 {
            break;
        }
    }
    Ok(out)
}

impl eframe::App for App {
    fn ui(&mut self, ui: &mut egui::Ui, _frame: &mut eframe::Frame) {
        let ctx = ui.ctx().clone();
        if self.shown.as_ref() != Some(&self.page) {
            self.shown = Some(self.page.clone());
            self.page_since = ctx.input(|i| i.time);
        }
        if self.settings.panel != Panel::None && self.shown_panel != self.settings.panel {
            self.shown_panel = self.settings.panel;
            self.panel_since = ctx.input(|i| i.time);
        }
        self.images.tick();
        self.ease_glow(ui.ctx());
        self.media_keys();
        self.player.tick();
        self.messages();
        self.keys(&ctx);
        let vol = if self.settings.muted { 0.0 } else { self.settings.volume };
        self.player.engine.set_volume(vol);

        // Dropped files: playlists open in import, sound goes to «Мои файлы».
        let dropped: Vec<std::path::PathBuf> = ctx.input(|i| i.raw.dropped_files.iter().map(|f| f.path().to_path_buf()).filter(|p| p.is_absolute()).collect());
        if !dropped.is_empty() {
            self.open_paths(dropped);
        }

        let title = match self.player.current() {
            Some(t) => format!("{} — {} · Muse", t.title, t.artist),
            None => "Muse".to_string(),
        };
        ctx.send_viewport_cmd(egui::ViewportCommand::Title(title));

        chrome::under(self, ui);
        bar::player_bar(self, ui);
        pages::sidebar(self, ui);
        bar::right_panel(self, ui);
        pages::central(self, ui);
        pages::dialogs(self, &ctx);
        pages::toasts(self, &ctx);
        chrome::buttons(self, &ctx);
        self.cursor.draw(&ctx);

        if self.player.playing() || self.searching || self.wave_loading {
            ctx.request_repaint_after(Duration::from_millis(100));
        } else {
            ctx.request_repaint_after(Duration::from_millis(500));
        }
        if self.player.changed {
            self.player.changed = false;
            self.save(true);
        } else {
            self.save(false);
        }
    }

    fn on_exit(&mut self, _gl: Option<&eframe::glow::Context>) {
        self.save(true);
    }
}
