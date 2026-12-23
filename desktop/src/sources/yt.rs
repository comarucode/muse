//! YouTube Music: search and radio through the music web client, audio
//! through the visionOS client (the phone's quick path), AAC in MP4 only.

use std::sync::Mutex;
use std::time::Instant;

use rand::Rng;
use regex::Regex;
use serde_json::{json, Value};

use crate::model::Track;
use crate::net::{self, s, walk, Res};

const MUSIC: &str = "https://music.youtube.com/youtubei/v1";

fn web_context() -> Value {
    json!({"client": {"clientName": "WEB_REMIX", "clientVersion": "1.20250310.01.00", "hl": "ru", "gl": "RU"}})
}

fn music_post(path: &str, mut body: Value) -> Res<Value> {
    body["context"] = web_context();
    net::post_json(&format!("{MUSIC}/{path}?prettyPrint=false"), &body, &[("Origin", "https://music.youtube.com")])
}

fn runs(v: &Value) -> String {
    v["runs"].as_array().map(|r| r.iter().map(|x| s(&x["text"])).collect::<String>()).unwrap_or_default()
}

fn big_art(thumbs: &Value) -> Option<String> {
    let last = thumbs.as_array()?.last()?;
    let u = s(&last["url"]);
    let re = Regex::new(r"=w\d+-h\d+.*$").unwrap();
    Some(re.replace(&u, "=w544-h544-l90-rj").to_string()).filter(|u| u.starts_with("http"))
}

/// People and album linked from a row's runs.
fn links(cols: &Value) -> (Vec<(String, String)>, Option<(String, String)>) {
    let mut people = vec![];
    let mut album = None;
    walk(cols, &mut |m| {
        if let (Some(text), Some(nav)) = (m.get("text"), m.get("navigationEndpoint")) {
            let id = s(&nav["browseEndpoint"]["browseId"]);
            let kind = s(&nav["browseEndpoint"]["browseEndpointContextSupportedConfigs"]["browseEndpointContextMusicConfig"]["pageType"]);
            if id.starts_with("UC") || kind.contains("ARTIST") {
                let n = s(text);
                if !people.iter().any(|(p, _): &(String, String)| p == &n) {
                    people.push((n, format!("yt:{id}")));
                }
            } else if id.starts_with("MPRE") || kind.contains("ALBUM") {
                album = Some((id, s(text)));
            }
        }
    });
    (people, album)
}

fn row_track(id: &str, title: &str, artist_fallback: &str, seconds: i64, art: Option<String>, cols: &Value) -> Track {
    let (people, album) = links(cols);
    let artist = if people.is_empty() {
        artist_fallback.trim().to_string()
    } else {
        people.iter().map(|p| p.0.clone()).collect::<Vec<_>>().join(", ")
    };
    let mut t = Track::make(&format!("yt{id}"), title, &artist, "", seconds, art, &format!("yt:{id}"));
    if let Some((aid, name)) = album {
        t.release_id = Some(aid);
        t.release_name = Some(name);
    }
    t.credits = people.into_iter().collect();
    t
}

fn clock(text: &str) -> Option<i64> {
    let m = Regex::new(r"^(?:(\d+):)?(\d+):(\d{2})$").unwrap().captures(text.trim())?;
    Some(m.get(1).map(|x| x.as_str().parse::<i64>().unwrap_or(0)).unwrap_or(0) * 3600 + m[2].parse::<i64>().ok()? * 60 + m[3].parse::<i64>().ok()?)
}

fn rows(j: &Value) -> Vec<Track> {
    rows_with(j, false)
}

fn rows_with(j: &Value, any_length: bool) -> Vec<Track> {
    let mut found = vec![];
    walk(j, &mut |m| {
        if let Some(r) = m.get("musicResponsiveListItemRenderer") {
            found.push(r.clone());
        }
    });
    let mut out = vec![];
    for r in found {
        let id = s(&r["playlistItemData"]["videoId"]);
        if id.is_empty() {
            continue;
        }
        let cols = &r["flexColumns"];
        let text = |i: usize| runs(&cols[i]["musicResponsiveListItemFlexColumnRenderer"]["text"]);
        let title = text(0);
        let second = text(1);
        let parts: Vec<&str> = second.split(" • ").collect();
        let fixed = runs(&r["fixedColumns"][0]["musicResponsiveListItemFixedColumnRenderer"]["text"]);
        let Some(seconds) = clock(parts.last().unwrap_or(&"")).or_else(|| clock(&fixed)).or(if any_length { Some(0) } else { None }) else { continue };
        if title.trim().is_empty() {
            continue;
        }
        let art = big_art(&r["thumbnail"]["musicThumbnailRenderer"]["thumbnail"]["thumbnails"]);
        // The plain search starts the line with what the row is.
        let kinds = ["Видео", "Песня", "Video", "Song", "Сингл", "Single", "Эпизод", "Episode"];
        // Podcast episodes are not music.
        if parts.first().map(|p| matches!(p.trim(), "Выпуск" | "Эпизод" | "Episode" | "Подкаст" | "Podcast")).unwrap_or(false)
            || parts.iter().any(|p| matches!(p.trim(), "Выпуск" | "Episode"))
        {
            continue;
        }
        let by = parts.iter().map(|p| p.trim()).find(|p| !kinds.contains(p)).unwrap_or("");
        out.push(row_track(&id, &title, by, seconds, art, cols));
    }
    out
}

pub fn search(q: &str) -> Res<Vec<Track>> {
    if !super::enabled(super::Source::YouTube) { return Ok(vec![]); }
    // The "Songs" filter.
    let j = music_post("search", json!({"query": q, "params": "EgWKAQIIAWoKEAkQBRAKEAMQBA=="}))?;
    let found = rows(&j);
    if !found.is_empty() {
        return Ok(found);
    }
    // Some networks get nothing with the filter: the plain search still
    // lists the songs, between videos and albums.
    let j = music_post("search", json!({"query": q}))?;
    let mut seen = std::collections::HashSet::new();
    Ok(rows_with(&j, true).into_iter().filter(|t| seen.insert(t.id)).collect())
}

pub fn radio(video: &str) -> Res<Vec<Track>> {
    if !super::enabled(super::Source::YouTube) { return Ok(vec![]); }
    let j = music_post("next", json!({"videoId": video, "playlistId": format!("RDAMVM{video}"), "isAudioOnly": true}))?;
    let mut found = vec![];
    walk(&j, &mut |m| {
        if let Some(r) = m.get("playlistPanelVideoRenderer") {
            found.push(r.clone());
        }
    });
    let mut out = vec![];
    for r in found {
        let id = s(&r["videoId"]);
        let title = runs(&r["title"]);
        let Some(seconds) = clock(&runs(&r["lengthText"])) else { continue };
        if id.is_empty() || id == video || title.trim().is_empty() || seconds > 900 {
            continue;
        }
        let byline = runs(&r["longBylineText"]);
        let art = big_art(&r["thumbnail"]["thumbnails"]);
        out.push(row_track(&id, &title, byline.split(" • ").next().unwrap_or(""), seconds, art, &r["longBylineText"]));
    }
    Ok(out)
}

/// An album's songs.
pub fn album(browse: &str) -> Res<(String, Option<String>, Vec<Track>)> {
    let j = music_post("browse", json!({"browseId": browse}))?;
    let mut title = String::new();
    let mut art = None;
    walk(&j, &mut |m| {
        if title.is_empty() {
            if let Some(h) = m.get("musicResponsiveHeaderRenderer").or_else(|| m.get("musicDetailHeaderRenderer")) {
                title = runs(&h["title"]);
                art = big_art(&h["thumbnail"]["musicThumbnailRenderer"]["thumbnail"]["thumbnails"])
                    .or_else(|| big_art(&h["thumbnail"]["croppedSquareThumbnailRenderer"]["thumbnail"]["thumbnails"]));
            }
        }
    });
    let mut list = rows(&j);
    for t in list.iter_mut() {
        if t.art.is_none() {
            t.art = art.clone();
        }
        t.release_id = Some(browse.to_string());
        t.release_name = Some(title.clone());
    }
    Ok((title, art, list))
}

/// An artist's popular songs.
pub fn artist(channel: &str) -> Res<(String, Option<String>, Vec<Track>)> {
    let j = music_post("browse", json!({"browseId": channel}))?;
    let mut name = String::new();
    let mut art = None;
    walk(&j, &mut |m| {
        if name.is_empty() {
            if let Some(h) = m.get("musicImmersiveHeaderRenderer").or_else(|| m.get("musicVisualHeaderRenderer")) {
                name = runs(&h["title"]);
                art = big_art(&h["thumbnail"]["musicThumbnailRenderer"]["thumbnail"]["thumbnails"]);
            }
        }
    });
    Ok((name, art, rows(&j)))
}

// ---------------------------------------------------------------- audio

pub(super) const VISION_UA: &str = "com.google.visionos.youtube/1.02(RealityDevice14,1; U; CPU visionOS 25_6_0 like Mac OS X; US)";
const LETTERS: &str = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789";

static VISITOR: Mutex<Option<(String, Instant)>> = Mutex::new(None);

fn pick(alphabet: &str, n: usize) -> String {
    let a: Vec<char> = alphabet.chars().collect();
    let mut r = rand::rng();
    (0..n).map(|_| a[r.random_range(0..a.len())]).collect()
}

fn vision(visitor: Option<&str>) -> Value {
    let mut c = json!({"client": {"clientName": "VISIONOS", "clientVersion": "1.02", "clientScreen": "WATCH", "platform": "MOBILE",
        "deviceMake": "Apple", "deviceModel": "RealityDevice14,1", "osName": "visionOS", "osVersion": "25.6.0.23O471",
        "hl": "en-US", "gl": "US", "utcOffsetMinutes": 0},
        "request": {"internalExperimentFlags": [], "useSsl": true}, "user": {"lockedSafetyMode": false}});
    if let Some(v) = visitor {
        c["client"]["visitorData"] = Value::String(v.into());
    }
    c
}

fn vision_post(url: &str, body: &Value) -> Res<Value> {
    net::post_json(url, body, &[("User-Agent", VISION_UA), ("X-Goog-Api-Format-Version", "2")])
}

fn visitor() -> Res<String> {
    if let Some((v, at)) = VISITOR.lock().unwrap().as_ref() {
        if at.elapsed().as_secs() < 6 * 3600 {
            return Ok(v.clone());
        }
    }
    let got = vision_post("https://www.youtube.com/youtubei/v1/visitor_id?prettyPrint=false", &json!({"context": vision(None)}))?;
    let v = s(&got["responseContext"]["visitorData"]);
    if v.is_empty() {
        return Err("YouTube: нет visitorData".into());
    }
    *VISITOR.lock().unwrap() = Some((v.clone(), Instant::now()));
    Ok(v)
}

/// The address of the best `audio/mp4` stream of a video.
pub fn audio(video: &str) -> Res<String> {
    let cpn = pick(&format!("{LETTERS}-_"), 16);
    let answer = vision_post(
        &format!("https://youtubei.googleapis.com/youtubei/v1/player?prettyPrint=false&t={}&id={video}", pick(LETTERS, 12)),
        &json!({"context": vision(Some(&visitor()?)), "videoId": video, "cpn": cpn, "contentCheckOk": true, "racyCheckOk": true}),
    )?;
    pick_audio(&answer, video, &cpn)
}

pub fn pick_audio(answer: &Value, video: &str, cpn: &str) -> Res<String> {
    let status = s(&answer["playabilityStatus"]["status"]);
    if status != "OK" {
        *VISITOR.lock().unwrap() = None;
        let why = s(&answer["playabilityStatus"]["reason"]);
        return Err(format!("YouTube: {status}{}", if why.is_empty() { String::new() } else { format!(" ({why})") }));
    }
    if s(&answer["videoDetails"]["videoId"]) != video {
        return Err("YouTube прислал другое видео".into());
    }
    let mut formats: Vec<&Value> = answer["streamingData"]["adaptiveFormats"]
        .as_array()
        .map(|a| a.iter().filter(|f| s(&f["mimeType"]).starts_with("audio/mp4") && !s(&f["url"]).is_empty()).collect())
        .unwrap_or_default();
    if formats.is_empty() {
        return Err("YouTube: нет прямого адреса звука".into());
    }
    let rate = |f: &Value| f["averageBitrate"].as_i64().or(f["bitrate"].as_i64()).unwrap_or(0);
    formats.sort_by_key(|f| -rate(f));
    Ok(format!("{}&cpn={cpn}", s(&formats[0]["url"])))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn picks_best_mp4() {
        let a = json!({"playabilityStatus": {"status": "OK"}, "videoDetails": {"videoId": "v"},
            "streamingData": {"adaptiveFormats": [
                {"mimeType": "audio/webm; codecs=\"opus\"", "url": "https://w", "bitrate": 160000},
                {"mimeType": "audio/mp4; codecs=\"mp4a.40.5\"", "url": "https://low", "bitrate": 48000},
                {"mimeType": "audio/mp4; codecs=\"mp4a.40.2\"", "url": "https://hi", "bitrate": 130000}]}});
        assert_eq!(pick_audio(&a, "v", "c").unwrap(), "https://hi&cpn=c");
        let bad = json!({"playabilityStatus": {"status": "LOGIN_REQUIRED"}});
        assert!(pick_audio(&bad, "v", "c").unwrap_err().contains("LOGIN_REQUIRED"));
    }

    #[test]
    fn clock_reads_lengths() {
        assert_eq!(clock("3:05"), Some(185));
        assert_eq!(clock("1:02:03"), Some(3723));
        assert_eq!(clock("x"), None);
    }
}
