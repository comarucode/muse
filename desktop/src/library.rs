//! The listener's own music: favourites, playlists, files from the disk,
//! what was played. One file, `library.json`.

use serde::{Deserialize, Serialize};

use crate::model::{now_secs, Playlist, Track};
use crate::store;

#[derive(Default, Serialize, Deserialize)]
pub struct Library {
    #[serde(default)]
    pub liked: Vec<Track>,
    #[serde(default)]
    pub playlists: Vec<Playlist>,
    /// Songs from files on this computer.
    #[serde(default)]
    pub local: Vec<Track>,
    #[serde(default)]
    pub history: Vec<Track>,
    /// Songs skipped in the first half minute: Muse Wave avoids them.
    #[serde(default)]
    pub skipped: Vec<i64>,
    #[serde(skip)]
    pub dirty: bool,
}

impl Library {
    pub fn load() -> Library {
        store::read_as("library").unwrap_or_default()
    }

    pub fn save(&mut self) {
        if self.dirty {
            store::write_as("library", self);
            self.dirty = false;
        }
    }

    pub fn is_liked(&self, t: &Track) -> bool {
        self.liked.iter().any(|x| x.id == t.id)
    }

    pub fn toggle_like(&mut self, t: &Track) -> bool {
        self.dirty = true;
        if let Some(i) = self.liked.iter().position(|x| x.id == t.id) {
            self.liked.remove(i);
            false
        } else {
            self.liked.insert(0, t.clone());
            true
        }
    }

    pub fn played(&mut self, t: &Track) {
        self.history.retain(|x| x.id != t.id);
        self.history.insert(0, t.clone());
        self.history.truncate(200);
        self.skipped.retain(|&x| x != t.id);
        self.dirty = true;
    }

    pub fn skip(&mut self, t: &Track) {
        if !self.skipped.contains(&t.id) {
            self.skipped.push(t.id);
            if self.skipped.len() > 500 {
                self.skipped.remove(0);
            }
            self.dirty = true;
        }
    }

    pub fn new_playlist(&mut self, title: &str, tracks: Vec<Track>) -> u64 {
        let id = self.playlists.iter().map(|p| p.id).max().unwrap_or(0) + 1;
        let title = if title.trim().is_empty() { format!("Плейлист {id}") } else { title.trim().to_string() };
        self.playlists.insert(0, Playlist { id, title, tracks, made: now_secs() });
        self.dirty = true;
        id
    }

    pub fn playlist(&self, id: u64) -> Option<&Playlist> {
        self.playlists.iter().find(|p| p.id == id)
    }

    pub fn playlist_mut(&mut self, id: u64) -> Option<&mut Playlist> {
        self.dirty = true;
        self.playlists.iter_mut().find(|p| p.id == id)
    }

    /// Adds songs that are not in the playlist yet; returns how many.
    pub fn add_to(&mut self, id: u64, tracks: &[Track]) -> usize {
        let Some(p) = self.playlist_mut(id) else { return 0 };
        let mut n = 0;
        for t in tracks {
            if !p.tracks.iter().any(|x| x.id == t.id) {
                p.tracks.push(t.clone());
                n += 1;
            }
        }
        n
    }

    pub fn like_all(&mut self, tracks: &[Track]) -> usize {
        let mut n = 0;
        for t in tracks.iter().rev() {
            if !self.is_liked(t) {
                self.liked.insert(0, t.clone());
                n += 1;
            }
        }
        self.dirty = true;
        n
    }

    pub fn add_local(&mut self, t: Track) {
        if !self.local.iter().any(|x| x.endpoint == t.endpoint) {
            self.local.insert(0, t);
            self.dirty = true;
        }
    }
}

/// A song from a file: tags when there are, the file name otherwise
/// («Исполнитель - Название.mp3» is split as on the phone).
pub fn track_from_file(path: &std::path::Path) -> Option<Track> {
    use symphonia::core::formats::probe::Hint;
    use symphonia::core::formats::FormatOptions;
    use symphonia::core::io::{MediaSourceStream, MediaSourceStreamOptions};
    use symphonia::core::meta::{MetadataOptions, StandardTag};

    let ext = path.extension()?.to_str()?.to_lowercase();
    if !["mp3", "m4a", "mp4", "aac", "flac", "ogg", "oga", "wav", "aif", "aiff", "mka", "webm", "caf"].contains(&ext.as_str()) {
        return None;
    }
    let stem = path.file_stem()?.to_string_lossy().to_string();
    let (mut artist, mut title) = match stem.split_once(" - ").or_else(|| stem.split_once(" – ")) {
        Some((a, t)) => (a.trim().to_string(), t.trim().to_string()),
        None => (String::new(), stem.trim().to_string()),
    };
    let mut album = None;
    let mut seconds = 0;
    if let Ok(file) = std::fs::File::open(path) {
        let mut hint = Hint::new();
        hint.with_extension(&ext);
        let mss = MediaSourceStream::new(Box::new(file), MediaSourceStreamOptions::default());
        if let Ok(mut reader) = symphonia::default::get_probe().probe(&hint, mss, FormatOptions::default(), MetadataOptions::default()) {
            if let Some(t) = reader.default_track(symphonia::core::formats::TrackType::Audio) {
                if let (Some(tb), Some(n)) = (t.time_base, t.num_frames) {
                    if let Some(time) = tb.calc_time(symphonia::core::units::Timestamp::new(n as i64)) {
                        seconds = time.as_secs_f64().round() as i64;
                    }
                }
            }
            let mut meta = reader.metadata();
            if let Some(rev) = meta.skip_to_latest() {
                for tag in rev.media.tags.iter() {
                    match &tag.std {
                        Some(StandardTag::TrackTitle(v)) if !v.trim().is_empty() => title = v.trim().to_string(),
                        Some(StandardTag::Artist(v)) if !v.trim().is_empty() => artist = v.trim().to_string(),
                        Some(StandardTag::Album(v)) if !v.trim().is_empty() => album = Some(v.trim().to_string()),
                        _ => {}
                    }
                }
            }
        }
    }
    if artist.is_empty() {
        artist = "Неизвестный исполнитель".into();
    }
    let full = path.to_string_lossy().to_string();
    let mut t = Track::make(&format!("local{full}"), &title, &artist, "", seconds, None, &format!("local:{full}"));
    t.id = -t.id;
    t.release_name = album;
    t.format = Some(ext.to_uppercase());
    t.provider = Some("Файл".into());
    Some(t)
}
