//! SoundCloud through its public web API, as on the phone: the client id the
//! web page itself uses, search, charts, related tracks, audio addresses.

use std::sync::Mutex;

use regex::Regex;
use serde_json::Value;

use crate::model::Track;
use crate::net::{self, enc, s, Res};
use crate::store;

pub const API: &str = "https://api-v2.soundcloud.com";

static CLIENT: Mutex<Option<String>> = Mutex::new(None);

fn find_id() -> Res<String> {
    let pats = [
        r#"["']clientId["']\s*:\s*["']([A-Za-z0-9_-]{20,})["']"#,
        r"client_id%3D([A-Za-z0-9_-]{20,})",
        r"client_id=([A-Za-z0-9_-]{20,})",
    ];
    for page in ["https://m.soundcloud.com/", "https://soundcloud.com/"] {
        let Ok(html) = net::get_text(page, &[]) else { continue };
        for p in pats {
            if let Some(m) = Regex::new(p).unwrap().captures(&html) {
                return Ok(m[1].to_string());
            }
        }
        // The desktop page keeps it in a script file.
        let scripts: Vec<String> = Regex::new(r#"<script[^>]+src="(https://a-v2\.sndcdn\.com/assets/[^"]+\.js)""#)
            .unwrap()
            .captures_iter(&html)
            .map(|c| c[1].to_string())
            .collect();
        for src in scripts.iter().rev().take(8) {
            if let Ok(js) = net::get_text(src, &[]) {
                if let Some(m) = Regex::new(r#"client_id\s*:\s*"([A-Za-z0-9_-]{20,})""#).unwrap().captures(&js) {
                    return Ok(m[1].to_string());
                }
            }
        }
    }
    Err("SoundCloud: не нашёлся ключ клиента".into())
}

fn id(refresh: bool) -> Res<String> {
    let mut g = CLIENT.lock().unwrap();
    if !refresh {
        if let Some(c) = g.as_ref() {
            return Ok(c.clone());
        }
        if let Some(Value::String(saved)) = store::read("soundcloud") {
            if !saved.is_empty() {
                *g = Some(saved.clone());
                return Ok(saved);
            }
        }
    }
    let found = find_id()?;
    store::write("soundcloud", &Value::String(found.clone()));
    *g = Some(found.clone());
    Ok(found)
}

pub fn json(url: impl Fn(&str) -> String) -> Res<Value> {
    match net::get_json(&url(&id(false)?), &[]) {
        Err(e) if e.contains("401") || e.contains("403") => net::get_json(&url(&id(true)?), &[]),
        other => other,
    }
}

fn codec(text: &str) -> Option<&'static str> {
    let t = text.to_lowercase();
    if t.contains("opus") {
        Some("Opus")
    } else if t.contains("mp4a") || t.contains("aac") {
        Some("AAC")
    } else if t.contains("mp3") || t.contains("audio/mpeg") {
        Some("MP3")
    } else {
        None
    }
}

/// A SoundCloud track object → a song, choosing the best rendition this
/// player decodes (MP3 or AAC; Opus is left out on the computer).
pub fn track(o: &Value, keep_locked: bool) -> Option<Track> {
    let id = s(&o["id"]);
    let title = s(&o["title"]).trim().to_string();
    let ms = o["duration"].as_i64().unwrap_or(0);
    if id.is_empty() || title.is_empty() || ms < 5000 {
        return None;
    }
    let rate_re = Regex::new(r"(?:^|[_-])(\d{2,3})k(?:$|[_-])").unwrap();
    let mut best: Option<(i64, String, Option<String>, bool)> = None;
    let list = o["media"]["transcodings"].as_array().cloned().unwrap_or_default();
    for t in &list {
        let url = s(&t["url"]);
        if !url.starts_with("https://") {
            continue;
        }
        let protocol = s(&t["format"]["protocol"]).to_lowercase();
        let mime = s(&t["format"]["mime_type"]).to_lowercase();
        let preset = s(&t["preset"]).to_lowercase();
        if (protocol != "progressive" && protocol != "hls") || preset.contains("abr") || t["snipped"] == Value::Bool(true) {
            continue;
        }
        let kind = codec(&format!("{preset} {mime}"));
        if kind == Some("Opus") || kind.is_none() {
            continue;
        }
        let declared: Option<i64> = rate_re.captures(&preset).and_then(|c| c[1].parse().ok());
        let rate = declared.unwrap_or(if kind == Some("MP3") { 128 } else { 0 });
        let tie = match kind {
            Some("AAC") => 4,
            Some("MP3") => 2,
            _ => 0,
        };
        // Progressive files seek at once; HLS has to come in first.
        let score = rate * 10 + tie + if protocol == "progressive" { 3 } else { 0 };
        if best.as_ref().is_none_or(|b| score > b.0) {
            let label = match (kind, declared) {
                (Some(k), Some(d)) => Some(format!("{k} · {d} кбит/с")),
                (Some(k), None) => Some(k.to_string()),
                _ => None,
            };
            best = Some((score, url, label, protocol == "hls"));
        }
    }
    let full = o["full_duration"].as_i64().unwrap_or(ms);
    let snippet = s(&o["policy"]) == "SNIP" || full - ms > 5000;
    if snippet {
        best = None;
    }
    let user = &o["user"];
    let raw = {
        let a = s(&o["artwork_url"]);
        if a.is_empty() { s(&user["avatar_url"]) } else { a }
    };
    let art = Some(raw.replace("-large.", "-t500x500.")).filter(|a| a.starts_with("http"));
    let artist = {
        let u = s(&user["username"]);
        if u.trim().is_empty() { "SoundCloud".to_string() } else { u }
    };
    let Some((_, url, label, hls)) = best else {
        let protected = s(&o["policy"]) == "BLOCK" || snippet || list.iter().any(|t| s(&t["format"]["protocol"]).contains("encrypted"));
        if !keep_locked || !protected {
            return None;
        }
        let mut t = Track::make(&format!("sc{id}"), &title, &artist, &s(&o["genre"]), (if snippet { full } else { ms }) / 1000, art, "");
        t.endpoint = None;
        t.locked = true;
        return Some(t);
    };
    let mut t = Track::make(&format!("sc{id}"), &title, &artist, &s(&o["genre"]), ms / 1000, art, &url);
    let auth = s(&o["track_authorization"]);
    t.auth = (!auth.is_empty()).then_some(auth);
    t.hls = hls;
    t.format = label;
    if !user["id"].is_null() {
        t.credits.insert(artist.clone(), format!("sc:{}", s(&user["id"])));
    }
    Some(t)
}

pub fn search(q: &str) -> Res<Vec<Track>> {
    if !super::enabled(super::Source::SoundCloud) { return Ok(vec![]); }
    let j = json(|c| format!("{API}/search/tracks?q={}&limit=40&offset=0&client_id={c}", enc(q)))?;
    Ok(j["collection"].as_array().map(|a| a.iter().filter_map(|o| track(o, true)).collect()).unwrap_or_default())
}

pub fn trending() -> Res<Vec<Track>> {
    if !super::enabled(super::Source::SoundCloud) { return Ok(vec![]); }
    let j = json(|c| format!("{API}/charts?kind=trending&genre=soundcloud%3Agenres%3Aall-music&limit=50&client_id={c}"))?;
    Ok(j["collection"].as_array().map(|a| a.iter().filter_map(|o| track(&o["track"], false)).collect()).unwrap_or_default())
}

pub fn sc_id(endpoint: &str) -> Option<String> {
    let d = url::form_urlencoded::parse(endpoint.as_bytes()).map(|(k, v)| format!("{k}{v}")).collect::<String>();
    let text = if d.is_empty() { endpoint.to_string() } else { d };
    Regex::new(r"(?:soundcloud:tracks:|/tracks/)(\d+)").unwrap().captures(&text).map(|c| c[1].to_string())
}

pub fn related(id: &str) -> Res<Vec<Track>> {
    if !super::enabled(super::Source::SoundCloud) { return Ok(vec![]); }
    let j = json(|c| format!("{API}/tracks/{id}/related?limit=30&client_id={c}"))?;
    Ok(j["collection"].as_array().map(|a| a.iter().filter_map(|o| track(o, false)).collect()).unwrap_or_default())
}

pub fn by_id(id: &str) -> Res<Option<Track>> {
    let j = json(|c| format!("{API}/tracks/{id}?client_id={c}"))?;
    Ok(track(&j, false))
}

pub fn user_tracks(user: &str) -> Res<Vec<Track>> {
    let j = json(|c| format!("{API}/users/{user}/toptracks?limit=40&client_id={c}"))?;
    Ok(j["collection"].as_array().map(|a| a.iter().filter_map(|o| track(o, false)).collect()).unwrap_or_default())
}

pub fn permalink(id: &str) -> Option<String> {
    json(|c| format!("{API}/tracks/{id}?client_id={c}")).ok().map(|j| s(&j["permalink_url"])).filter(|u| !u.is_empty())
}

/// The real audio address behind a transcoding.
pub fn stream_url(t: &Track) -> Res<String> {
    let e = t.endpoint();
    let sep = if e.contains('?') { '&' } else { '?' };
    let auth = t.auth.as_ref().map(|a| format!("&track_authorization={}", enc(a))).unwrap_or_default();
    let j = json(|c| format!("{e}{sep}client_id={c}{auth}"))?;
    let u = s(&j["url"]);
    if !u.starts_with("http") {
        return Err("SoundCloud: нет адреса звука".into());
    }
    Ok(u)
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn picks_aac_over_mp3_and_skips_opus() {
        let o = json!({"id": 7, "title": "Песня", "duration": 200000, "user": {"username": "Автор", "id": 3},
            "media": {"transcodings": [
                {"url": "https://x/opus", "preset": "opus_0_0", "format": {"protocol": "hls", "mime_type": "audio/ogg; codecs=\"opus\""}},
                {"url": "https://x/mp3", "preset": "mp3_1_0", "format": {"protocol": "progressive", "mime_type": "audio/mpeg"}},
                {"url": "https://x/aac", "preset": "aac_160k", "format": {"protocol": "hls", "mime_type": "audio/mp4; codecs=\"mp4a.40.2\""}}
            ]}});
        let t = track(&o, false).unwrap();
        assert_eq!(t.endpoint(), "https://x/aac");
        assert!(t.hls);
        assert_eq!(t.format.as_deref(), Some("AAC · 160 кбит/с"));
        assert_eq!(t.credits.get("Автор").map(String::as_str), Some("sc:3"));
    }

    #[test]
    fn snippet_is_locked() {
        let o = json!({"id": 8, "title": "Т", "duration": 30000, "full_duration": 200000, "policy": "SNIP", "user": {"username": "А"},
            "media": {"transcodings": [{"url": "https://x/mp3", "preset": "mp3_0_0", "format": {"protocol": "progressive", "mime_type": "audio/mpeg"}}]}});
        assert!(track(&o, false).is_none());
        assert!(track(&o, true).unwrap().locked);
    }
}
