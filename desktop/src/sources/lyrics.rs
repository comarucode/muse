//! Song texts from LRCLIB: lines with times when there are, plain text
//! otherwise.

use serde_json::Value;

use crate::model::Track;
use crate::names::spelling;
use crate::net::{self, enc, s, Res};

#[derive(Clone, Debug, PartialEq)]
pub struct Line {
    pub at: f64,
    pub text: String,
}

#[derive(Clone, Debug, PartialEq)]
pub enum Lyrics {
    Synced(Vec<Line>),
    Plain(String),
    Instrumental,
    None,
}

pub fn parse_lrc(text: &str) -> Vec<Line> {
    let re = regex::Regex::new(r"\[(\d+):(\d{1,2})(?:[.:](\d{1,3}))?\]").unwrap();
    let mut out = vec![];
    for raw in text.lines() {
        let stamps: Vec<f64> = re
            .captures_iter(raw)
            .map(|c| {
                let frac = c.get(3).map(|f| {
                    let v: f64 = f.as_str().parse().unwrap_or(0.0);
                    v / 10f64.powi(f.as_str().len() as i32)
                });
                c[1].parse::<f64>().unwrap_or(0.0) * 60.0 + c[2].parse::<f64>().unwrap_or(0.0) + frac.unwrap_or(0.0)
            })
            .collect();
        if stamps.is_empty() {
            continue;
        }
        let words = re.replace_all(raw, "").trim().to_string();
        for at in stamps {
            out.push(Line { at, text: words.clone() });
        }
    }
    out.sort_by(|a, b| a.at.partial_cmp(&b.at).unwrap_or(std::cmp::Ordering::Equal));
    out
}

fn from_record(o: &Value) -> Lyrics {
    if o["instrumental"] == Value::Bool(true) {
        return Lyrics::Instrumental;
    }
    let synced = s(&o["syncedLyrics"]);
    if !synced.trim().is_empty() {
        let lines = parse_lrc(&synced);
        if lines.len() > 2 {
            return Lyrics::Synced(lines);
        }
    }
    let plain = s(&o["plainLyrics"]);
    if !plain.trim().is_empty() {
        return Lyrics::Plain(plain.trim().to_string());
    }
    Lyrics::None
}

fn clean_title(t: &str) -> String {
    let re = regex::Regex::new(r"(?i)\s*[\(\[][^)\]]*(official|video|audio|lyric|клип|remaster|visualizer)[^)\]]*[\)\]]").unwrap();
    re.replace_all(t, "").trim().to_string()
}

pub fn find(t: &Track) -> Res<Lyrics> {
    let title = clean_title(&t.title);
    let artist = t.lead().to_string();
    let exact = format!(
        "https://lrclib.net/api/get?artist_name={}&track_name={}&duration={}",
        enc(&artist),
        enc(&title),
        t.seconds
    );
    let ua = [("User-Agent", "Muse desktop (https://github.com/comarucode/muse)")];
    if let Ok(o) = net::get_json(&exact, &ua) {
        let l = from_record(&o);
        if l != Lyrics::None {
            return Ok(l);
        }
    }
    let q = format!("https://lrclib.net/api/search?q={}", enc(&format!("{artist} {title}")));
    let list = net::get_json(&q, &ua)?;
    let want = spelling(&title);
    let mut best: Option<(i64, Lyrics)> = None;
    for o in list.as_array().into_iter().flatten() {
        let off = (o["duration"].as_f64().unwrap_or(0.0) as i64 - t.seconds).abs();
        if off > 6 || !spelling(&s(&o["trackName"])).contains(&want) {
            continue;
        }
        let l = from_record(o);
        let rank = match l {
            Lyrics::Synced(_) => 100,
            Lyrics::Plain(_) => 50,
            Lyrics::Instrumental => 10,
            Lyrics::None => continue,
        } - off;
        if best.as_ref().is_none_or(|b| rank > b.0) {
            best = Some((rank, l));
        }
    }
    Ok(best.map(|b| b.1).unwrap_or(Lyrics::None))
}

/// The line being sung at [at] seconds.
pub fn current(lines: &[Line], at: f64) -> Option<usize> {
    let i = lines.partition_point(|l| l.at <= at);
    i.checked_sub(1)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn reads_lrc() {
        let l = parse_lrc("[00:01.50]Раз\n[00:03.00][00:10.00]Два\nбез времени\n[01:02.123]Три");
        assert_eq!(l.len(), 4);
        assert_eq!(l[0].at, 1.5);
        assert_eq!(l[3].text, "Три");
        assert!((l[3].at - 62.123).abs() < 1e-9);
        assert_eq!(current(&l, 0.5), None);
        assert_eq!(current(&l, 3.2), Some(1));
    }
    #[test]
    fn title_without_video_notes() {
        assert_eq!(clean_title("Песня (Official Video)"), "Песня");
        assert_eq!(clean_title("Песня (feat. X)"), "Песня (feat. X)");
    }
}
