//! Playlists from other places: links to Yandex Music and Spotify. Each song
//! is then found on YouTube Music or SoundCloud, as on the phone.

use regex::Regex;
use serde_json::Value;

use crate::model::Track;
use crate::net::{self, enc, s, Res, UA};

/// A song from a list somewhere else.
#[derive(Clone, Debug)]
pub struct Row {
    pub title: String,
    pub artist: String,
    pub seconds: i64,
    pub album: Option<String>,
    pub cover: Option<String>,
    /// Plays as it is (from a .muse file).
    pub direct: Option<Track>,
}

impl Row {
    pub fn probe(&self) -> Track {
        let mut t = Track::make(&format!("{}{}", self.artist, self.title), &self.title, &self.artist, "", self.seconds, self.cover.clone(), "");
        t.endpoint = None;
        t.release_name = self.album.clone();
        t
    }
}

#[derive(Clone, Debug)]
pub struct List {
    pub title: String,
    pub cover: Option<String>,
    pub rows: Vec<Row>,
    pub from: String,
}

#[derive(Debug, PartialEq)]
pub enum Link {
    Yandex(String, &'static str),
    Spotify(String, String),
}

pub fn parse(text: &str) -> Option<Link> {
    if let Some(m) = Regex::new(r"spotify:(playlist|album|track):([A-Za-z0-9]+)").unwrap().captures(text) {
        return Some(Link::Spotify(m[1].into(), m[2].into()));
    }
    for m in Regex::new(r#"https?://[^\s<>"]+"#).unwrap().find_iter(text) {
        let Ok(u) = url::Url::parse(m.as_str()) else { continue };
        let host = u.host_str().unwrap_or("").to_lowercase();
        let segs: Vec<String> = u.path_segments().map(|p| p.filter(|x| !x.is_empty()).map(str::to_string).collect()).unwrap_or_default();
        if host == "open.spotify.com" || host == "play.spotify.com" {
            let segs: Vec<&String> = segs.iter().filter(|p| !p.starts_with("intl-") && *p != "embed").collect();
            for w in segs.windows(2) {
                if ["playlist", "album", "track"].contains(&w[0].as_str()) {
                    return Some(Link::Spotify(w[0].clone(), w[1].clone()));
                }
            }
            continue;
        }
        if !host.starts_with("music.yandex.") {
            continue;
        }
        let at = |n: &str| segs.iter().position(|x| x == n);
        let after = |n: &str| at(n).and_then(|i| segs.get(i + 1)).cloned();
        if let (Some(us), Some(ls)) = (at("users"), at("playlists")) {
            if ls == us + 2 && ls + 1 < segs.len() {
                return Some(Link::Yandex(format!("/users/{}/playlists/{}", enc(&segs[us + 1]), enc(&segs[ls + 1])), "Плейлист"));
            }
        }
        if let Some(id) = after("playlists").or_else(|| after("playlist")) {
            return Some(Link::Yandex(format!("/playlist/{}", enc(&id)), "Плейлист"));
        }
        if let Some(id) = after("track") {
            return Some(Link::Yandex(format!("/tracks/{}", enc(&id)), "Трек"));
        }
        if let Some(id) = after("album") {
            return Some(Link::Yandex(format!("/albums/{}/with-tracks", enc(&id)), "Альбом"));
        }
    }
    None
}

fn ya_art(v: &Value) -> Option<String> {
    let u = s(v).trim().replace("%%", "400x400");
    if u.is_empty() {
        None
    } else if u.starts_with("https://") {
        Some(u)
    } else if let Some(r) = u.strip_prefix("http://") {
        Some(format!("https://{r}"))
    } else if let Some(r) = u.strip_prefix("//") {
        Some(format!("https://{r}"))
    } else {
        Some(format!("https://{u}"))
    }
}

fn ya_row(o: &Value) -> Option<Row> {
    let title = s(&o["title"]).trim().to_string();
    let mut artist = o["artists"]
        .as_array()
        .map(|a| a.iter().map(|x| s(&x["name"]).trim().to_string()).filter(|x| !x.is_empty()).collect::<Vec<_>>().join(", "))
        .unwrap_or_default();
    if artist.is_empty() {
        artist = s(&o["ugcArtistName"]).trim().to_string();
    }
    if title.is_empty() || artist.is_empty() {
        return None;
    }
    let album = &o["albums"][0];
    Some(Row {
        title,
        artist,
        seconds: o["durationMs"].as_i64().unwrap_or(0) / 1000,
        album: album["title"].as_str().map(str::to_string),
        cover: ya_art(if o["coverUri"].is_null() { &album["coverUri"] } else { &o["coverUri"] }),
        direct: None,
    })
}

const YA: &str = "https://api.music.yandex.net";

fn ya_get(path: &str, form: Option<String>) -> Res<Value> {
    let url = format!("{YA}{path}");
    let j = match form {
        None => net::get_json(&url, &[]),
        Some(f) => {
            let res = net::agent()
                .post(&url)
                .header("Content-Type", "application/x-www-form-urlencoded")
                .header("Accept", "application/json")
                .send(f)
                .map_err(|e| net::explain(&url, e))?;
            let status = res.status().as_u16();
            let text = res.into_body().read_to_string().map_err(|e| e.to_string())?;
            if status != 200 {
                return Err(format!("Яндекс · HTTP {status}"));
            }
            serde_json::from_str(&text).map_err(|e| e.to_string())
        }
    };
    match j {
        Err(e) if e.contains("451") => Err("Яндекс Музыка не открывается из этой страны".into()),
        Err(e) if e.contains("404") => Err("Яндекс: такого плейлиста нет или он закрыт".into()),
        other => Ok(other?["result"].clone()),
    }
}

pub fn yandex(path: &str, kind: &str) -> Res<List> {
    let result = ya_get(path, None)?;
    let mut rows = vec![];
    let mut title = kind.to_string();
    let mut cover = None;
    if let Some(list) = result.as_array() {
        rows.extend(list.iter().filter_map(ya_row));
        if let Some(r) = rows.first() {
            title = r.title.clone();
            cover = r.cover.clone();
        }
    } else if result.is_object() {
        title = s(&result["title"]).trim().to_string();
        cover = ya_art(&result["cover"]["uri"]).or_else(|| ya_art(&result["coverUri"])).or_else(|| ya_art(&result["ogImage"]));
        if let Some(vols) = result["volumes"].as_array() {
            for disc in vols {
                rows.extend(disc.as_array().into_iter().flatten().filter_map(ya_row));
            }
        } else {
            let mut order = vec![];
            let mut by_key = std::collections::HashMap::new();
            let mut bare = vec![];
            for e in result["tracks"].as_array().into_iter().flatten() {
                let full = &e["track"];
                let key = if e["id"].is_null() { s(&full["id"]) } else { s(&e["id"]) };
                order.push(key.clone());
                if full.is_object() {
                    if let Some(r) = ya_row(full) {
                        by_key.insert(key, r);
                    }
                } else if !key.is_empty() {
                    bare.push(if e["albumId"].is_null() { key } else { format!("{key}:{}", s(&e["albumId"])) });
                }
            }
            for part in bare.chunks(100) {
                let more = ya_get("/tracks", Some(format!("track-ids={}", enc(&part.join(",")))))?;
                for o in more.as_array().into_iter().flatten() {
                    if let Some(r) = ya_row(o) {
                        by_key.insert(s(&o["id"]), r);
                    }
                }
            }
            rows.extend(order.iter().filter_map(|k| by_key.remove(k)));
        }
        if cover.is_none() {
            cover = rows.first().and_then(|r| r.cover.clone());
        }
    }
    if rows.is_empty() {
        return Err("в списке нет песен".into());
    }
    Ok(List { title: if title.is_empty() { kind.into() } else { title }, cover, rows, from: "Яндекс Музыка".into() })
}

pub fn spotify(kind: &str, id: &str) -> Res<List> {
    let html = net::get_text(&format!("https://open.spotify.com/embed/{kind}/{id}"), &[("User-Agent", UA), ("Accept-Language", "ru")])?;
    spotify_embed(&html)
}

pub fn spotify_embed(html: &str) -> Res<List> {
    let m = Regex::new(r#"(?s)<script id="__NEXT_DATA__" type="application/json">(.*?)</script>"#)
        .unwrap()
        .captures(html)
        .ok_or("Spotify: страница без данных")?;
    let j: Value = serde_json::from_str(&m[1]).map_err(|e| e.to_string())?;
    let e = &j["props"]["pageProps"]["state"]["data"]["entity"];
    if e.is_null() {
        // A private playlist: the embed answers 404 without a login.
        return Err("Spotify не показывает этот список: он закрытый. Открой его в Spotify, ⋯ → «Сделать общедоступным» — и вставь ссылку снова".into());
    }
    let cover = e["coverArt"]["sources"][0]["url"].as_str().map(str::to_string);
    let mut rows = vec![];
    if let Some(list) = e["trackList"].as_array() {
        for o in list {
            if !o["entityType"].is_null() && s(&o["entityType"]) != "track" {
                continue;
            }
            let artist = s(&o["subtitle"]).split(',').map(|a| a.replace('\u{a0}', " ").trim().to_string()).filter(|a| !a.is_empty()).collect::<Vec<_>>().join(", ");
            let title = s(&o["title"]);
            if title.is_empty() || artist.is_empty() {
                continue;
            }
            rows.push(Row { title, artist, seconds: o["duration"].as_i64().unwrap_or(0) / 1000, album: None, cover: cover.clone(), direct: None });
        }
    } else if s(&e["type"]) == "track" {
        let artist = e["artists"].as_array().map(|a| a.iter().map(|x| s(&x["name"])).collect::<Vec<_>>().join(", ")).unwrap_or_default();
        let title = if e["name"].is_null() { s(&e["title"]) } else { s(&e["name"]) };
        if !title.is_empty() && !artist.is_empty() {
            rows.push(Row { title, artist, seconds: e["duration"].as_i64().unwrap_or(0) / 1000, album: None, cover: cover.clone(), direct: None });
        }
    }
    if rows.is_empty() {
        return Err("в списке нет песен".into());
    }
    let title = if e["name"].is_null() { s(&e["title"]) } else { s(&e["name"]) };
    Ok(List { title: if title.is_empty() { "Из Spotify".into() } else { title }, cover, rows, from: "Spotify".into() })
}

pub fn open(link: &Link) -> Res<List> {
    match link {
        Link::Yandex(path, kind) => yandex(path, kind),
        Link::Spotify(kind, id) => spotify(kind, id),
    }
}

/// The same song in YouTube Music or SoundCloud, strictly: a near miss would
/// put the wrong song into the playlist for good.
pub fn find(row: &Row) -> Option<Track> {
    if let Some(d) = &row.direct {
        let e = d.endpoint();
        if e.starts_with("yt:") || e.contains("soundcloud") || e.starts_with("http") {
            return Some(d.clone());
        }
    }
    let probe = row.probe();
    super::find_elsewhere(&probe, &[]).ok().map(|mut t| {
        if t.art.is_none() {
            t.art = row.cover.clone();
        }
        t
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn links() {
        assert_eq!(parse("смотри https://music.yandex.ru/users/ivan/playlists/3?x=1"), Some(Link::Yandex("/users/ivan/playlists/3".into(), "Плейлист")));
        assert_eq!(parse("https://music.yandex.ru/album/123/track/456"), Some(Link::Yandex("/tracks/456".into(), "Трек")));
        assert_eq!(parse("https://music.yandex.com/album/77"), Some(Link::Yandex("/albums/77/with-tracks".into(), "Альбом")));
        assert_eq!(parse("https://open.spotify.com/intl-de/playlist/37i9dQ?si=1"), Some(Link::Spotify("playlist".into(), "37i9dQ".into())));
        assert_eq!(parse("spotify:album:abc"), Some(Link::Spotify("album".into(), "abc".into())));
        assert_eq!(parse("https://example.com"), None);
    }
}
