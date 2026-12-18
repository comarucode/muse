//! The queue and what plays now: shuffle, repeat, Muse Wave, the sleep
//! timer, and the other service when one refuses a song.

use std::sync::mpsc::{self, Receiver, Sender};
use std::thread;
use std::time::{Duration, Instant};

use rand::seq::SliceRandom;
use serde::{Deserialize, Serialize};

use crate::audio::engine::{Engine, Event};
use crate::model::Track;
use crate::sources::{self, Playable};

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize, Default)]
pub enum Repeat {
    #[default]
    Off,
    All,
    One,
}

#[derive(Clone, Debug, PartialEq)]
pub enum State {
    Idle,
    /// Asking the service for the audio address.
    Finding,
    Loading,
    Playing,
    Failed(String),
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Sleep {
    Off,
    At(Instant),
    EndOfSong,
}

enum Msg {
    Resolved { id: u64, result: Result<Playable, String> },
    WaveMore { id: u64, tracks: Vec<Track> },
}

#[derive(Serialize, Deserialize, Default)]
pub struct Session {
    pub queue: Vec<Track>,
    pub index: Option<usize>,
    pub position: f64,
    #[serde(default)]
    pub wave: bool,
}

pub struct Player {
    pub engine: Engine,
    events: Receiver<Event>,
    tx: Sender<Msg>,
    rx: Receiver<Msg>,
    pub queue: Vec<Track>,
    /// The order before shuffling, to go back to.
    original: Option<Vec<Track>>,
    pub index: Option<usize>,
    pub shuffle: bool,
    pub repeat: Repeat,
    pub state: State,
    pub provider: String,
    pub format: Option<String>,
    /// Muse Wave: the queue grows by itself from what is liked.
    pub wave: bool,
    wave_asked: Option<usize>,
    pub sleep: Sleep,
    load: u64,
    /// Services already tried for this song.
    tried: Vec<String>,
    /// The recording playing in place of the current song, if any.
    stand_in: Option<Track>,
    fell_back: bool,
    /// Where to start once the song is loaded (restoring the last session).
    start_at: f64,
    pub duration: Option<f64>,
    started: Option<Instant>,
    /// Played long enough to count (history, Wave).
    pub counted: bool,
    /// For the UI: a song started, finished, failed.
    pub news: Vec<News>,
    ctx: Option<egui::Context>,
    pub changed: bool,
}

pub enum News {
    Started(Track),
    Skipped(Track),
    Listened(Track),
    Stand(Track, Track),
}

impl Player {
    pub fn new(device: Option<String>) -> Player {
        let (engine, events) = Engine::start(device);
        let (tx, rx) = mpsc::channel();
        Player {
            engine,
            events,
            tx,
            rx,
            queue: vec![],
            original: None,
            index: None,
            shuffle: false,
            repeat: Repeat::Off,
            state: State::Idle,
            provider: String::new(),
            format: None,
            wave: false,
            wave_asked: None,
            sleep: Sleep::Off,
            load: 0,
            tried: vec![],
            stand_in: None,
            fell_back: false,
            start_at: 0.0,
            duration: None,
            started: None,
            counted: false,
            news: vec![],
            ctx: None,
            changed: false,
        }
    }

    pub fn set_ctx(&mut self, ctx: egui::Context) {
        self.ctx = Some(ctx);
    }

    pub fn current(&self) -> Option<&Track> {
        self.index.and_then(|i| self.queue.get(i))
    }

    pub fn playing(&self) -> bool {
        !self.engine.paused() && matches!(self.state, State::Playing | State::Loading | State::Finding)
    }

    pub fn position(&self) -> f64 {
        match self.state {
            State::Playing => self.engine.position(),
            _ => self.start_at,
        }
    }

    pub fn length(&self) -> f64 {
        match (self.current(), self.duration) {
            (Some(t), _) if t.seconds > 0 => t.seconds as f64,
            (_, Some(d)) if d > 0.0 => d,
            _ => 0.0,
        }
    }

    /// Plays [list] from [at]: the list becomes the queue.
    pub fn play_list(&mut self, list: Vec<Track>, at: usize) {
        let list: Vec<Track> = list.into_iter().filter(|t| !t.locked).collect();
        if list.is_empty() {
            return;
        }
        let at = at.min(list.len() - 1);
        self.wave = false;
        self.original = None;
        self.queue = list;
        if self.shuffle {
            self.shuffle_rest(at);
        } else {
            self.index = Some(at);
        }
        self.start(0.0);
    }

    pub fn play_one(&mut self, t: Track, context: &[Track]) {
        let at = context.iter().position(|x| x.id == t.id);
        match at {
            Some(i) => self.play_list(context.to_vec(), i),
            None => self.play_list(vec![t], 0),
        }
    }

    fn shuffle_rest(&mut self, at: usize) {
        self.original = Some(self.queue.clone());
        let cur = self.queue.remove(at);
        self.queue.shuffle(&mut rand::rng());
        self.queue.insert(0, cur);
        self.index = Some(0);
    }

    pub fn set_shuffle(&mut self, on: bool) {
        self.shuffle = on;
        self.changed = true;
        let Some(i) = self.index else { return };
        if on {
            self.shuffle_rest(i);
        } else if let Some(orig) = self.original.take() {
            let id = self.queue[i].id;
            self.queue = orig;
            self.index = self.queue.iter().position(|t| t.id == id).or(Some(0));
        }
    }

    pub fn cycle_repeat(&mut self) {
        self.repeat = match self.repeat {
            Repeat::Off => Repeat::All,
            Repeat::All => Repeat::One,
            Repeat::One => Repeat::Off,
        };
        self.changed = true;
    }

    pub fn toggle(&mut self) {
        match &self.state {
            State::Idle | State::Failed(_) if self.current().is_some() => {
                let at = self.start_at;
                self.start(at);
            }
            _ => {
                let p = !self.engine.paused();
                self.engine.set_paused(p);
            }
        }
        self.changed = true;
    }

    pub fn seek(&mut self, t: f64) {
        let t = t.clamp(0.0, (self.length() - 0.5).max(0.0));
        match self.state {
            State::Playing => self.engine.seek(t),
            _ => self.start_at = t,
        }
    }

    pub fn next(&mut self) {
        self.advance(true, true);
    }

    pub fn previous(&mut self) {
        if self.position() > 4.0 {
            self.seek(0.0);
            return;
        }
        if let Some(i) = self.index {
            if i > 0 {
                self.index = Some(i - 1);
                self.start(0.0);
            } else {
                self.seek(0.0);
            }
        }
    }

    pub fn jump(&mut self, i: usize) {
        if i < self.queue.len() {
            self.note_skip();
            self.index = Some(i);
            self.start(0.0);
        }
    }

    pub fn play_next(&mut self, t: Track) {
        match self.index {
            Some(i) => self.queue.insert(i + 1, t),
            None => {
                self.queue.push(t);
                self.index = Some(self.queue.len() - 1);
                self.start(0.0);
            }
        }
        self.changed = true;
    }

    pub fn enqueue(&mut self, tracks: Vec<Track>) {
        let empty = self.index.is_none();
        self.queue.extend(tracks.into_iter().filter(|t| !t.locked));
        if empty && !self.queue.is_empty() {
            self.index = Some(0);
            self.start(0.0);
        }
        self.changed = true;
    }

    pub fn remove(&mut self, i: usize) {
        if i >= self.queue.len() {
            return;
        }
        match self.index {
            Some(c) if c == i => {
                self.queue.remove(i);
                if self.queue.is_empty() {
                    self.index = None;
                    self.engine.stop();
                    self.state = State::Idle;
                } else {
                    self.index = Some(i.min(self.queue.len() - 1));
                    self.start(0.0);
                }
            }
            Some(c) if c > i => {
                self.queue.remove(i);
                self.index = Some(c - 1);
            }
            _ => {
                self.queue.remove(i);
            }
        }
        self.changed = true;
    }

    pub fn move_item(&mut self, from: usize, to: usize) {
        if from >= self.queue.len() || to >= self.queue.len() || from == to {
            return;
        }
        let cur = self.index.map(|i| self.queue[i].id);
        let t = self.queue.remove(from);
        self.queue.insert(to, t);
        self.index = cur.and_then(|id| self.queue.iter().position(|t| t.id == id));
        self.changed = true;
    }

    pub fn start_wave(&mut self, tracks: Vec<Track>) {
        self.play_list(tracks, 0);
        self.wave = true;
        self.wave_asked = None;
    }

    fn note_skip(&mut self) {
        if let (Some(t), false) = (self.current().cloned(), self.counted) {
            if self.started.is_some_and(|s| s.elapsed().as_secs() < 30) && matches!(self.state, State::Playing) {
                self.news.push(News::Skipped(t));
            }
        }
    }

    fn advance(&mut self, by_hand: bool, allow_wrap: bool) {
        if by_hand {
            self.note_skip();
        }
        let Some(i) = self.index else { return };
        if !by_hand && self.repeat == Repeat::One {
            self.start(0.0);
            return;
        }
        if i + 1 < self.queue.len() {
            self.index = Some(i + 1);
            self.start(0.0);
        } else if allow_wrap && (self.repeat == Repeat::All || by_hand) && !self.wave && self.queue.len() > 1 {
            self.index = Some(0);
            self.start(0.0);
        } else {
            // The end of the queue.
            self.engine.stop();
            self.engine.set_paused(true);
            self.state = State::Idle;
            self.start_at = 0.0;
        }
    }

    fn start(&mut self, at: f64) {
        let Some(t) = self.current().cloned() else { return };
        self.load += 1;
        self.tried.clear();
        self.stand_in = None;
        self.fell_back = false;
        self.start_at = at;
        self.duration = None;
        self.counted = false;
        self.started = None;
        self.state = State::Finding;
        self.provider = t.source().to_string();
        self.format = t.format.clone();
        self.engine.stop();
        self.engine.set_paused(false);
        self.resolve(t, false);
        self.changed = true;
    }

    fn resolve(&mut self, t: Track, other: bool) {
        let id = self.load;
        let tx = self.tx.clone();
        let ctx = self.ctx.clone();
        let tried = self.tried.clone();
        thread::spawn(move || {
            let result = if other {
                let skip: Vec<&str> = tried.iter().map(String::as_str).collect();
                sources::find_elsewhere(&t, &skip).and_then(|o| {
                    let mut p = sources::resolve(&o)?;
                    p.stand_in = Some(o);
                    Ok(p)
                })
            } else {
                sources::resolve_remembered(&t)
            };
            let _ = tx.send(Msg::Resolved { id, result });
            if let Some(c) = ctx {
                c.request_repaint();
            }
        });
    }

    /// Call every frame.
    pub fn tick(&mut self) {
        while let Ok(m) = self.rx.try_recv() {
            match m {
                Msg::Resolved { id, result } if id == self.load => match result {
                    Ok(p) => {
                        self.provider = p.provider.clone();
                        self.format = p.format.clone();
                        if let (Some(o), Some(t)) = (p.stand_in.clone(), self.current().cloned()) {
                            // A remembered stand-in is simply where it plays from.
                            let known = sources::remembered(&t).is_some_and(|r| r.endpoint() == o.endpoint());
                            if !known {
                                self.news.push(News::Stand(t, o));
                            }
                        }
                        self.stand_in = p.stand_in.clone();
                        self.state = State::Loading;
                        self.engine.load(id, p.input, self.start_at);
                    }
                    Err(e) => {
                        // A search elsewhere asks every service left: none
                        // had the song, so nothing is left to try.
                        if self.fell_back {
                            for s in ["YouTube", "SoundCloud"] {
                                if !self.tried.iter().any(|x| x == s) {
                                    self.tried.push(s.into());
                                }
                            }
                        }
                        self.failed(e)
                    }
                },
                Msg::WaveMore { id, tracks } if id == self.load || self.wave => {
                    let known: std::collections::HashSet<i64> = self.queue.iter().map(|t| t.id).collect();
                    self.queue.extend(tracks.into_iter().filter(|t| !known.contains(&t.id) && !t.locked));
                    self.changed = true;
                }
                _ => {}
            }
        }
        while let Ok(e) = self.events.try_recv() {
            match e {
                Event::Ready { id, duration } if id == self.load => {
                    self.state = State::Playing;
                    self.duration = duration;
                    self.started = Some(Instant::now());
                    if let Some(t) = self.current().cloned() {
                        // It plays: the stand-in that made it play is where
                        // this song starts from next time.
                        if let Some(o) = &self.stand_in {
                            sources::remember(&t, o);
                        }
                        self.news.push(News::Started(t));
                    }
                }
                Event::Ended { id } if id == self.load => {
                    if self.sleep == Sleep::EndOfSong {
                        self.sleep = Sleep::Off;
                        self.engine.set_paused(true);
                        self.state = State::Idle;
                        self.start_at = 0.0;
                        self.advance_index_only();
                    } else {
                        self.advance(false, true);
                    }
                }
                Event::Failed { id, error } if id == self.load => self.failed(error),
                _ => {}
            }
        }
        if let (State::Playing, false) = (&self.state, self.counted) {
            let len = self.length();
            let pos = self.engine.position();
            if pos > 30.0 || (len > 0.0 && pos > len * 0.6) {
                self.counted = true;
                if let Some(t) = self.current().cloned() {
                    self.news.push(News::Listened(t));
                }
            }
        }
        if let Sleep::At(when) = self.sleep {
            if Instant::now() >= when {
                self.sleep = Sleep::Off;
                self.engine.set_paused(true);
                self.changed = true;
            }
        }
        // Muse Wave: more songs when the queue is about to run out.
        if self.wave {
            if let Some(i) = self.index {
                if i + 3 >= self.queue.len() && self.wave_asked != Some(self.queue.len()) {
                    self.wave_asked = Some(self.queue.len());
                    let seed = self.queue[i].clone();
                    let tx = self.tx.clone();
                    let id = self.load;
                    thread::spawn(move || {
                        if let Ok(mut more) = sources::related(&seed) {
                            more.shuffle(&mut rand::rng());
                            let _ = tx.send(Msg::WaveMore { id, tracks: more.into_iter().take(15).collect() });
                        }
                    });
                }
            }
        }
    }

    fn advance_index_only(&mut self) {
        if let Some(i) = self.index {
            if i + 1 < self.queue.len() {
                self.index = Some(i + 1);
            }
        }
    }

    fn failed(&mut self, error: String) {
        let Some(t) = self.current().cloned() else { return };
        let provider = if self.provider.is_empty() { t.source().to_string() } else { self.provider.clone() };
        if !self.tried.contains(&provider) {
            self.tried.push(provider.clone());
        }
        // The stand-in it was started from fails too: not next time.
        if self.stand_in.take().is_some() {
            sources::forget(&t);
        }
        // Every service not tried yet gets its go before giving up.
        let left = ["YouTube", "SoundCloud"].iter().any(|s| !self.tried.iter().any(|x| x == s));
        if left && !t.is_local() && self.tried.len() < 4 {
            self.fell_back = true;
            self.state = State::Finding;
            self.resolve(t, true);
            return;
        }
        let first = self.tried.first().cloned().unwrap_or_default();
        self.state = State::Failed(if first.is_empty() { error } else { format!("{first}: {error}") });
        self.engine.set_paused(true);
        self.changed = true;
    }

    pub fn retry(&mut self) {
        let at = self.start_at;
        self.start(at);
    }

    pub fn session(&self) -> Session {
        Session { queue: self.queue.clone(), index: self.index, position: self.position(), wave: self.wave }
    }

    pub fn restore(&mut self, s: Session) {
        self.queue = s.queue;
        self.index = s.index.filter(|&i| i < self.queue.len());
        self.start_at = s.position.max(0.0);
        self.wave = s.wave;
        self.state = State::Idle;
        self.engine.set_paused(true);
    }

    pub fn sleep_left(&self) -> Option<Duration> {
        match self.sleep {
            Sleep::At(w) => Some(w.saturating_duration_since(Instant::now())),
            _ => None,
        }
    }
}
