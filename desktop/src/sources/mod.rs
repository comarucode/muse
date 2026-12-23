//! Where songs come from and how they turn into sound.

pub mod links;
pub mod lyrics;
pub mod musefile;
pub mod sc;
pub mod yt;

use std::collections::HashSet;
use std::sync::mpsc;
use std::thread;

use regex::Regex;

use crate::audio::engine::Input;
use crate::model::Track;
use crate::names::spelling;
use crate::net::{Res, UA};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Source {
    All,
    YouTube,
    SoundCloud,
}

use std::sync::atomic::{AtomicU8, Ordering};
static ENABLED: AtomicU8 = AtomicU8::new(Source::All as u8);
pub fn set_enabled(s: Source) { ENABLED.store(s as u8, Ordering::Relaxed); }
pub fn enabled(s: Source) -> bool {
    let pick = ENABLED.load(Ordering::Relaxed);
    pick == Source::All as u8 || pick == s as u8
}

impl Source {
    pub fn label(self) -> &'static str {
        match self {
            Source::All => "Везде",
            Source::YouTube => "YouTube Music",
            Source::SoundCloud => "SoundCloud",
        }
    }
}

/// Searches; with [Source::All] both services at once, taking turns in the
/// list so that each is visible near the top.
pub fn search(q: &str, src: Source) -> Res<Vec<Track>> {
    let src = if !enabled(Source::YouTube) { Source::SoundCloud }
        else if !enabled(Source::SoundCloud) { Source::YouTube } else { src };
    let found = match src {
        Source::YouTube => vec![yt::search(q)?],
        Source::SoundCloud => vec![sc::search(q)?],
        Source::All => {
            let (tx, rx) = mpsc::channel();
            for (i, f) in [yt::search as fn(&str) -> Res<Vec<Track>>, sc::search].into_iter().enumerate() {
                let tx = tx.clone();
                let q = q.to_string();
                thread::spawn(move || {
                    let _ = tx.send((i, f(&q)));
                });
            }
            drop(tx);
            let mut got = vec![vec![], vec![]];
            let mut errors = vec![];
            for (i, r) in rx {
                match r {
                    Ok(l) => got[i] = l,
                    Err(e) => errors.push(e),
                }
            }
            if errors.len() == 2 {
                return Err(errors.join("; "));
            }
            got
        }
    };
    Ok(originals_first(mix(&found), q))
}

pub fn mix(found: &[Vec<Track>]) -> Vec<Track> {
    let playable = found.iter().flatten().any(|t| !t.locked);
    let mut out = vec![];
    let mut seen = HashSet::new();
    let longest = found.iter().map(Vec::len).max().unwrap_or(0);
    for i in 0..longest {
        for l in found {
            if let Some(t) = l.get(i) {
                if !(t.locked && playable) && seen.insert(t.id) {
                    out.push(t.clone());
                }
            }
        }
    }
    out
}

fn altered() -> Regex {
    Regex::new(r"\b(remix|cover|sped|slowed|nightcore|karaoke|instrumental|live|8d|reverb|mashup|remake|version|bootleg|flip|rework|vip|acoustic|bass boosted|ремикс|кавер|минус|караоке|ремейк|акустика)\b").unwrap()
}

fn changed(title: &str, asked: &str) -> bool {
    altered().find_iter(&title.to_lowercase()).any(|m| !asked.contains(m.as_str()))
}

pub fn originals_first(found: Vec<Track>, query: &str) -> Vec<Track> {
    let asked = query.to_lowercase();
    let (a, b): (Vec<_>, Vec<_>) = found.into_iter().partition(|t| !changed(&t.title, &asked));
    a.into_iter().chain(b).collect()
}

/// The candidate most likely to be the same recording, or none.
pub fn same_song(wanted: &Track, candidates: &[Track]) -> Option<Track> {
    let split = Regex::new(r"[(\[]| - ").unwrap();
    let plain = |s: &str| spelling(split.split(&s.to_lowercase()).next().unwrap_or(""));
    let title = plain(&wanted.title);
    let artist = spelling(Regex::new(r",| и ").unwrap().split(&wanted.artist).next().unwrap_or(""));
    let asked = wanted.title.to_lowercase();
    let mut best = None;
    let mut score_best = 0.0;
    for c in candidates {
        let spelt = format!(" {} ", spelling(&c.title));
        let off = (c.seconds - wanted.seconds).abs();
        let length_ok = wanted.seconds <= 0 || off <= 8;
        if c.locked || !c.live() || !length_ok || title.is_empty() || !spelt.contains(&format!(" {title} ")) {
            continue;
        }
        if changed(&c.title, &asked) {
            continue;
        }
        let mut score = 20.0 - if wanted.seconds > 0 { off as f64 } else { 0.0 };
        if spelling(&c.artist).contains(&artist) {
            score += 20.0;
        } else if spelt.contains(&format!(" {artist} ")) {
            score += 10.0;
        } else if wanted.seconds <= 0 {
            // Without a length, the artist must be there.
            continue;
        }
        if score > score_best {
            best = Some(c.clone());
            score_best = score;
        }
    }
    best
}

/// Like [same_song], but the artist must be credited and the length close.
pub fn verified(t: &Track, candidates: &[Track]) -> Option<Track> {
    let artist = spelling(Regex::new(r",| и | & ").unwrap().split(&t.artist).next().unwrap_or(""));
    if artist.is_empty() {
        return None;
    }
    let ok: Vec<Track> = candidates
        .iter()
        .filter(|c| {
            let credit = format!(" {} {} ", spelling(&c.artist), spelling(&c.title));
            c.live() && credit.contains(&format!(" {artist} ")) && (t.seconds <= 0 || (c.seconds - t.seconds).abs() <= 4)
        })
        .cloned()
        .collect();
    same_song(t, &ok)
}

/// What to search other services with: the artist and the bare title,
/// without «(Official Video)» and «Artist - » in front.
pub fn query_for(t: &Track) -> String {
    let artist = Regex::new(r"(?i),| & | feat\.? ").unwrap().split(&t.artist).next().unwrap_or("").trim().to_string();
    let mut title = Regex::new(r"[(\[][^)\]]*[)\]]").unwrap().replace_all(&t.title, " ").to_string();
    if let Some(dash) = title.find(" - ") {
        if !artist.is_empty() && spelling(&title[..dash]).contains(&spelling(&artist)) {
            title = title[dash + 3..].to_string();
        }
    }
    let title = title.split_whitespace().collect::<Vec<_>>().join(" ");
    if artist.is_empty() {
        title
    } else {
        format!("{artist} {title}")
    }
}

/// The same recording found on YouTube Music or SoundCloud. Every service
/// not in [skip] is asked; when none has a strictly checked match, the same
/// title of about the same length wins over silence.
pub fn find_elsewhere(t: &Track, skip: &[&str]) -> Res<Track> {
    let t = &as_credited(t);
    let q = query_for(t);
    let mut last = String::from("не нашлось");
    let mut offered: Vec<Track> = vec![];
    for (name, f) in [("YouTube", yt::search as fn(&str) -> Res<Vec<Track>>), ("SoundCloud", sc::search)] {
        if skip.contains(&name) || !enabled(if name == "YouTube" { Source::YouTube } else { Source::SoundCloud }) {
            continue;
        }
        match f(&q) {
            Ok(found) => {
                let open: Vec<Track> = found.into_iter().filter(|c| !c.locked && c.endpoint() != t.endpoint()).collect();
                if let Some(m) = verified(t, &open) {
                    return Ok(m);
                }
                offered.extend(open);
            }
            Err(e) => last = e,
        }
    }
    if std::env::var("MUSE_DEBUG").is_ok() {
        eprintln!("find_elsewhere: {} — {} [{}] q={q:?}", t.artist, t.title, t.seconds);
        for c in offered.iter().take(12) {
            eprintln!("   {} — {} [{}] {}", c.artist, c.title, c.seconds, c.source());
        }
    }
    if t.seconds > 0 {
        if let Some(m) = same_song(t, &offered) {
            return Ok(m);
        }
    }
    Err(format!("нет той же записи: {last}"))
}

/// A re-upload names the channel as the artist and puts «Artist - Title» in
/// the title: the song as it would be credited, for matching.
pub fn as_credited(t: &Track) -> Track {
    let bare = Regex::new(r"[(\[][^)\]]*[)\]]").unwrap().replace_all(&t.title, " ").to_string();
    let mut out = t.clone();
    if let Some(dash) = bare.find(" - ") {
        let (left, right) = (bare[..dash].trim(), bare[dash + 3..].trim());
        // «Title - Remastered» and the like stay as they are.
        let lead = spelling(t.lead());
        if !left.is_empty() && !right.is_empty() && (lead.is_empty() || !spelling(left).contains(&lead)) && !changed(right, "") {
            let right = right.split(" // ").next().unwrap_or(right).split(" | ").next().unwrap_or(right).trim();
            out.artist = left.to_string();
            out.title = right.to_string();
        }
    }
    out
}

// ------------------------------------------------------ Remembered stand-ins

use std::collections::HashMap;
use std::sync::Mutex;

/// The recording that played in place of a song whose own service would
/// not, by the song's endpoint. Kept in standins.json.
static WORKED: Mutex<Option<HashMap<String, Track>>> = Mutex::new(None);

fn with_worked<R>(f: impl FnOnce(&mut HashMap<String, Track>) -> R) -> R {
    let mut g = WORKED.lock().unwrap_or_else(|e| e.into_inner());
    let map = g.get_or_insert_with(|| crate::store::read_as("standins").unwrap_or_default());
    f(map)
}

pub fn remembered(t: &Track) -> Option<Track> {
    with_worked(|m| m.get(t.endpoint()).cloned())
}

/// [t] played from [other]: start from it next time.
pub fn remember(t: &Track, other: &Track) {
    if t.endpoint().is_empty() || t.is_local() {
        return;
    }
    with_worked(|m| {
        if m.get(t.endpoint()).map(|o| o.endpoint()) == Some(other.endpoint()) {
            return;
        }
        if m.len() >= 400 {
            if let Some(k) = m.keys().next().cloned() {
                m.remove(&k);
            }
        }
        m.insert(t.endpoint().to_string(), other.clone());
        crate::store::write_as("standins", m);
    });
}

pub fn forget(t: &Track) {
    with_worked(|m| {
        if m.remove(t.endpoint()).is_some() {
            crate::store::write_as("standins", m);
        }
    });
}

/// The remembered stand-in first; when it no longer plays, it is forgotten
/// and the song goes the usual way.
pub fn resolve_remembered(t: &Track) -> Res<Playable> {
    if let Some(o) = remembered(t) {
        match resolve(&o) {
            Ok(mut p) => {
                p.stand_in = Some(o);
                return Ok(p);
            }
            Err(_) => forget(t),
        }
    }
    resolve(t)
}

pub struct Playable {
    pub input: Input,
    pub provider: String,
    pub format: Option<String>,
    /// The song that actually plays, when it is a stand-in from elsewhere.
    pub stand_in: Option<Track>,
}

fn url_input(url: String, hls: bool, hint: Option<&str>) -> Input {
    Input::Url { url, headers: vec![("User-Agent".into(), UA.into())], hls, hint: hint.map(str::to_string) }
}

/// What to play for a song: its own service, and when that refuses, the
/// same recording from the other one.
pub fn resolve(t: &Track) -> Res<Playable> {
    let e = t.endpoint().to_string();
    if let Some(path) = e.strip_prefix("local:") {
        return Ok(Playable { input: Input::File(path.into()), provider: "Файл".into(), format: t.format.clone(), stand_in: None });
    }
    if let Some(id) = e.strip_prefix("yt:") {
        let first = if enabled(Source::YouTube) { yt::audio(id) } else { Err("YouTube отключён".into()) };
        match first {
            Ok(url) => {
                return Ok(Playable { input: Input::Url { url, headers: vec![("User-Agent".into(), yt::VISION_UA.into())], hls: false, hint: Some("m4a".into()) }, provider: "YouTube".into(), format: Some("AAC".into()), stand_in: None })
            }
            Err(refused) => {
                let other = find_elsewhere(t, &["YouTube"]).map_err(|_| refused.clone())?;
                let mut p = resolve_soundcloud(&other).map_err(|_| refused)?;
                p.stand_in = Some(other);
                return Ok(p);
            }
        }
    }
    if e.starts_with("ya:") || e.starts_with("vk:") || e.starts_with("sp:") || e.contains("audius.co/") || e.is_empty() {
        let other = find_elsewhere(t, &[])?;
        let mut p = resolve(&other)?;
        p.stand_in = Some(other);
        return Ok(p);
    }
    if e.contains("soundcloud.com") && !enabled(Source::SoundCloud) {
        let other = find_elsewhere(t, &["SoundCloud"])?;
        let mut p = resolve(&other)?;
        p.stand_in = Some(other);
        return Ok(p);
    }
    if e.contains("soundcloud.com") {
        return match resolve_soundcloud(t) {
            Ok(p) => Ok(p),
            Err(first) => {
                // A song saved long ago can hold an outdated address.
                if let Some(Ok(Some(fresh))) = sc::sc_id(&e).map(|id| sc::by_id(&id)) {
                    if let Ok(mut p) = resolve_soundcloud(&fresh) {
                        p.stand_in = Some(fresh);
                        return Ok(p);
                    }
                }
                let other = find_elsewhere(t, &["SoundCloud"]).map_err(|_| first.clone())?;
                let mut p = resolve(&other).map_err(|_| first)?;
                p.stand_in = Some(other);
                Ok(p)
            }
        };
    }
    if e.starts_with("http") {
        return Ok(Playable { input: url_input(e, t.hls, None), provider: t.source().to_string(), format: t.format.clone(), stand_in: None });
    }
    Err("этот источник на компьютере не играет".into())
}

fn resolve_soundcloud(t: &Track) -> Res<Playable> {
    let url = sc::stream_url(t)?;
    let hint = if t.format.as_deref().unwrap_or("").starts_with("MP3") { Some("mp3") } else { None };
    Ok(Playable { input: url_input(url, t.hls, hint), provider: "SoundCloud".into(), format: t.format.clone(), stand_in: None })
}

/// Songs that go well with [seed]: YouTube Music's radio or SoundCloud's
/// related tracks.
pub fn related(seed: &Track) -> Res<Vec<Track>> {
    let e = seed.endpoint();
    if let Some(id) = e.strip_prefix("yt:") {
        return yt::radio(id);
    }
    if let Some(id) = sc::sc_id(e) {
        return sc::related(&id);
    }
    let q = format!("{} {}", seed.lead(), seed.title);
    if let Ok(found) = yt::search(&q) {
        if let Some(first) = found.first() {
            return yt::radio(first.endpoint().trim_start_matches("yt:"));
        }
    }
    for t in sc::search(&q)? {
        if let Some(id) = sc::sc_id(t.endpoint()) {
            return sc::related(&id);
        }
    }
    Ok(vec![])
}

/// A web page for the song, to send to someone.
pub fn link_for(t: &Track) -> Option<String> {
    let e = t.endpoint();
    if let Some(id) = e.strip_prefix("yt:") {
        return Some(format!("https://music.youtube.com/watch?v={id}"));
    }
    sc::sc_id(e).and_then(|id| sc::permalink(&id))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn t(title: &str, artist: &str, s: i64) -> Track {
        Track::make(&format!("x{title}{artist}{s}"), title, artist, "", s, None, &format!("yt:{title}"))
    }

    #[test]
    fn same_song_skips_remixes_and_wrong_length() {
        let want = t("Группа крови", "Кино", 287);
        let c = vec![t("Группа крови (Remix)", "Кино", 286), t("Группа крови", "Кино", 400), t("Группа крови", "Kino", 285)];
        let m = same_song(&want, &c).unwrap();
        assert_eq!(m.artist, "Kino");
    }

    #[test]
    fn mix_takes_turns() {
        let a = vec![t("a1", "x", 1), t("a2", "x", 1)];
        let b = vec![t("b1", "y", 1)];
        let m: Vec<String> = mix(&[a, b]).into_iter().map(|t| t.title).collect();
        assert_eq!(m, vec!["a1", "b1", "a2"]);
    }
}

#[cfg(test)]
mod query_tests {
    use super::*;

    #[test]
    fn query_is_artist_and_bare_title() {
        let t = Track::make("x", "Nirvana - Smells Like Teen Spirit (Official Video)", "Nirvana", "", 300, None, "yt:x");
        assert_eq!(query_for(&t), "Nirvana Smells Like Teen Spirit");
        let t = Track::make("y", "Мой друг [Remastered]", "Кино, Цой", "", 200, None, "yt:y");
        assert_eq!(query_for(&t), "Кино Мой друг");
    }

    #[test]
    fn re_uploads_are_credited_to_the_artist_in_the_title() {
        let t = Track::make("x", "Rick Astley - Never Gonna Give You Up [HQ]", "AllKindsOfStuff", "", 0, None, "yt:x");
        let c = as_credited(&t);
        assert_eq!((c.artist.as_str(), c.title.as_str()), ("Rick Astley", "Never Gonna Give You Up"));
        let t = Track::make("y", "The Weeknd - Blinding Lights // Lyrics + Español", "BrunoTraductor 2", "", 0, None, "yt:y");
        assert_eq!(as_credited(&t).title, "Blinding Lights");
        let t = Track::make("z", "Smells Like Teen Spirit", "Nirvana", "", 300, None, "yt:z");
        assert_eq!(as_credited(&t).artist, "Nirvana");
    }

    #[test]
    fn stand_ins_are_remembered_and_forgotten() {
        let dir = std::env::temp_dir().join(format!("muse-standins-{}", std::process::id()));
        std::env::set_var("MUSE_HOME", &dir);
        let t = Track::make("a", "Song", "Artist", "", 200, None, "yt:a");
        let o = Track::make("b", "Song", "Artist", "", 201, None, "https://api-v2.soundcloud.com/x");
        remember(&t, &o);
        assert_eq!(remembered(&t).map(|x| x.id), Some(o.id));
        forget(&t);
        assert!(remembered(&t).is_none());
        let _ = std::fs::remove_dir_all(dir);
    }
}
