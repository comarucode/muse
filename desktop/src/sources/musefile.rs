//! A playlist as a file: the phone's `.muse` (readable JSON), and Dotify's
//! `.dotifyplaylist`. Files written here open on the phone and back.

use serde_json::{json, Value};

use super::links::{List, Row};
use crate::model::{key_of, Track, COVERS};
use crate::net::s;

pub const EXT: &str = "muse";

fn travels(t: &Track) -> bool {
    matches!(&t.endpoint, Some(e) if e != "probe" && !e.starts_with("local:"))
}

pub fn encode(title: &str, tracks: &[Track]) -> String {
    let list: Vec<Value> = tracks
        .iter()
        .map(|t| {
            let mut o = json!({"id": t.id, "title": t.title, "artist": t.artist, "seconds": t.seconds, "cover": t.cover});
            if !t.genre.is_empty() {
                o["genre"] = json!(t.genre);
            }
            if let Some(a) = t.art.as_ref().filter(|a| a.starts_with("http")) {
                o["art"] = json!(a);
            }
            if let Some(a) = &t.release_name {
                o["album"] = json!(a);
            }
            if travels(t) {
                o["endpoint"] = json!(t.endpoint);
                if let Some(p) = &t.provider {
                    o["provider"] = json!(p);
                }
                if let Some(f) = &t.format {
                    o["format"] = json!(f);
                }
                if t.hls {
                    o["hls"] = json!(true);
                }
                if let Some(a) = &t.auth {
                    if t.endpoint().contains("soundcloud.com") {
                        o["auth"] = json!(a);
                    }
                }
            }
            o
        })
        .collect();
    let made = {
        let secs = crate::model::now_secs();
        let days = secs / 86400;
        let (y, m, d) = civil(days as i64);
        format!("{y:04}-{m:02}-{d:02}T{:02}:{:02}:{:02}.000Z", secs / 3600 % 24, secs / 60 % 60, secs % 60)
    };
    serde_json::to_string_pretty(&json!({
        "muse": "playlist", "version": 1, "title": title.trim(), "made": made, "count": list.len(), "tracks": list
    }))
    .unwrap_or_default()
}

/// Days since 1970 → year, month, day.
fn civil(z: i64) -> (i64, u32, u32) {
    let z = z + 719468;
    let era = z.div_euclid(146097);
    let doe = z - era * 146097;
    let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365;
    let y = yoe + era * 400;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let d = (doy - (153 * mp + 2) / 5 + 1) as u32;
    let m = if mp < 10 { mp + 3 } else { mp - 9 } as u32;
    (if m <= 2 { y + 1 } else { y }, m, d)
}

pub fn file_name(title: &str) -> String {
    let mut name: String = title.chars().map(|c| if "\\/:*?\"<>|".contains(c) || (c as u32) < 32 { ' ' } else { c }).collect();
    name = name.split_whitespace().collect::<Vec<_>>().join(" ");
    if name.is_empty() || name.starts_with('.') {
        name = format!("Плейлист {name}").trim().to_string();
    }
    if name.chars().count() > 80 {
        name = name.chars().take(80).collect::<String>().trim().to_string();
    }
    format!("{name}.{EXT}")
}

pub fn read(text: &str) -> Result<List, String> {
    let clean = text.trim_start_matches('\u{feff}');
    let j: Value = serde_json::from_str(clean).map_err(|_| "это не плейлист".to_string())?;
    if j["muse"] != json!("playlist") {
        return read_dotify(&j);
    }
    let rows: Vec<Row> = j["tracks"].as_array().into_iter().flatten().filter_map(muse_row).collect();
    if rows.is_empty() {
        return Err("в плейлисте нет песен".into());
    }
    let title = s(&j["title"]).trim().to_string();
    Ok(List { title: if title.is_empty() { "Плейлист".into() } else { title }, cover: rows.iter().find_map(|r| r.cover.clone()), rows, from: "Файл .muse".into() })
}

fn muse_row(o: &Value) -> Option<Row> {
    let title = s(&o["title"]).trim().to_string();
    let artist = s(&o["artist"]).trim().to_string();
    if title.is_empty() || artist.is_empty() {
        return None;
    }
    let seconds = o["seconds"].as_f64().unwrap_or(0.0).round() as i64;
    let art = o["art"].as_str().filter(|a| a.starts_with("https://")).map(str::to_string);
    let album = o["album"].as_str().map(str::to_string);
    let direct = match o["endpoint"].as_str() {
        Some(e) if !e.is_empty() && !e.starts_with("local:") => {
            let id = o["id"].as_i64().unwrap_or_else(|| key_of(e));
            let cover = o["cover"].as_str().filter(|c| COVERS.contains(c)).map(str::to_string).unwrap_or_else(|| COVERS[(id.rem_euclid(8)) as usize].into());
            Some(Track {
                id,
                title: title.clone(),
                artist: artist.clone(),
                genre: o["genre"].as_str().unwrap_or("Музыка").to_string(),
                seconds,
                cover,
                art: art.clone(),
                endpoint: Some(e.to_string()),
                auth: o["auth"].as_str().map(str::to_string),
                hls: o["hls"] == json!(true),
                format: o["format"].as_str().map(str::to_string),
                release_id: None,
                release_name: album.clone(),
                credits: Default::default(),
                provider: o["provider"].as_str().map(str::to_string),
                locked: false,
            })
        }
        _ => None,
    };
    Some(Row { title, artist, seconds, album, cover: art, direct })
}

fn text(v: &Value) -> String {
    v.as_str().map(|x| x.trim().to_string()).unwrap_or_default()
}

fn https(v: &Value) -> Option<String> {
    let s = text(v);
    if s.starts_with("https://") {
        Some(s)
    } else if let Some(r) = s.strip_prefix("http://") {
        Some(format!("https://{r}"))
    } else {
        s.strip_prefix("//").map(|r| format!("https://{r}"))
    }
}

fn read_dotify(j: &Value) -> Result<List, String> {
    let lists: Vec<&Value> = if j.is_array() {
        vec![j]
    } else if j["tracks"].is_array() {
        vec![j]
    } else if let Some(ps) = j["playlists"].as_array() {
        ps.iter().filter(|p| p["tracks"].is_array()).collect()
    } else if j["playlist"].is_object() {
        vec![&j["playlist"]]
    } else {
        return Err("это не плейлист".into());
    };
    let mut rows = vec![];
    let mut seen = std::collections::HashSet::new();
    for l in &lists {
        let tracks = if l.is_array() { l.as_array() } else { l["tracks"].as_array() };
        for o in tracks.into_iter().flatten() {
            let o = if o["track"].is_object() { &o["track"] } else { o };
            let title = if o["title"].is_null() { text(&o["name"]) } else { text(&o["title"]) };
            let names: Vec<String> = o["artists"]
                .as_array()
                .map(|a| a.iter().map(|x| if x.is_object() { text(&x["name"]) } else { text(x) }).filter(|x| !x.is_empty()).collect())
                .unwrap_or_default();
            let artist = if names.is_empty() {
                if o["artist"].is_object() { text(&o["artist"]["name"]) } else { text(&o["artist"]) }
            } else {
                names.join(", ")
            };
            if title.is_empty() || artist.is_empty() {
                continue;
            }
            let raw = if o["duration"].is_null() { &o["duration_ms"] } else { &o["duration"] };
            let mut len = raw.as_f64().or_else(|| raw.as_str().and_then(|x| x.parse().ok())).unwrap_or(0.0);
            if (o["duration"].is_null() && !o["duration_ms"].is_null()) || len > 36000.0 {
                len /= 1000.0;
            }
            if !seen.insert(format!("{}\0{}", artist.to_lowercase(), title.to_lowercase())) {
                continue;
            }
            let album = if o["album"].is_object() { text(if o["album"]["title"].is_null() { &o["album"]["name"] } else { &o["album"]["title"] }) } else { text(&o["album"]) };
            rows.push(Row {
                title,
                artist,
                seconds: len.round() as i64,
                album: (!album.is_empty()).then_some(album),
                cover: https(if o["cover_art"].is_null() { &o["cover"] } else { &o["cover_art"] }),
                direct: None,
            });
        }
    }
    if rows.is_empty() {
        return Err("в плейлисте нет песен".into());
    }
    let first = lists[0];
    let title = if lists.len() == 1 && first.is_object() { if first["title"].is_null() { text(&first["name"]) } else { text(&first["title"]) } } else { String::new() };
    Ok(List { title: if title.is_empty() { "Из Dotify".into() } else { title }, cover: rows.first().and_then(|r| r.cover.clone()), rows, from: "Dotify".into() })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn round_trip_keeps_where_songs_play() {
        let mut a = Track::make("ytabc", "Группа крови", "Кино", "", 287, Some("https://i/x.jpg".into()), "yt:abc");
        a.release_name = Some("Группа крови".into());
        let mut local = Track::make("l", "Своё", "Я", "", 60, None, "local:C:/music/a.mp3");
        local.format = Some("MP3".into());
        let text = encode("Ночная дорога", &[a.clone(), local]);
        assert!(!text.contains("C:/music"));
        let l = read(&text).unwrap();
        assert_eq!(l.title, "Ночная дорога");
        assert_eq!(l.rows.len(), 2);
        assert_eq!(l.rows[0].direct.as_ref().unwrap().endpoint(), "yt:abc");
        assert!(l.rows[1].direct.is_none());
        assert!(text.contains("\"made\": \"20"));
    }

    #[test]
    fn reads_phone_file() {
        let phone = r#"{"muse": "playlist", "version": 1, "title": "Т", "made": "2026-12-18T16:40:00.000Z", "count": 1,
          "tracks": [{"id": 5, "title": "Песня", "artist": "А", "seconds": 200, "cover": "tiles", "endpoint": "https://api-v2.soundcloud.com/media/soundcloud:tracks:1/x/stream/hls", "hls": true, "auth": "k"}]}"#;
        let l = read(phone).unwrap();
        let d = l.rows[0].direct.as_ref().unwrap();
        assert!(d.hls);
        assert_eq!(d.auth.as_deref(), Some("k"));
        assert_eq!(d.cover, "tiles");
    }

    #[test]
    fn reads_dotify() {
        let d = r#"{"title": "Dotify list", "tracks": [{"title": "A", "artists": [{"name": "B"}], "duration": 180}, {"title": "A", "artists": ["B"], "duration": 180}]}"#;
        let l = read(d).unwrap();
        assert_eq!(l.rows.len(), 1);
        assert_eq!(l.title, "Dotify list");
    }

    #[test]
    fn names() {
        assert_eq!(file_name("Ночь: дорога?"), "Ночь дорога.muse");
        assert_eq!(civil(0), (1970, 1, 1));
        assert_eq!(civil(20805), (2026, 12, 18));
    }
}
