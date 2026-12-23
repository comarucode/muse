//! Where the decoder reads bytes from: a file, an HTTP address read in
//! pieces (so seeking anywhere is quick) or an HLS playlist glued together.

use std::io::{self, Read, Seek, SeekFrom};
use std::sync::{Arc, Condvar, Mutex};
use std::thread;
use std::time::Duration;

use symphonia::core::io::MediaSource;

use crate::net;

const CHUNK: u64 = 256 * 1024;
/// Pieces asked for in one request.
fn span(url: &str) -> u64 {
    if net::host(url).ends_with(".googlevideo.com") { 1 } else { 8 }
}

#[test]
fn youtube_uses_one_bounded_chunk() {
    assert_eq!(span("https://rr1.googlevideo.com/videoplayback") * CHUNK, 256 * 1024);
    assert_eq!(span("https://example.org/song"), 8);
}

struct State {
    chunks: Vec<Option<Box<[u8]>>>,
    len: u64,
    /// Where the decoder reads now: the downloader goes there first.
    want: u64,
    failed: Option<String>,
    closed: bool,
    /// Bytes fetched, for the buffering line under the progress bar.
    have: u64,
}

struct Shared {
    st: Mutex<State>,
    cv: Condvar,
}

/// An HTTP file in 256 KB pieces. The piece the decoder needs is fetched
/// first, the rest follows in order, so a seek to the end costs one request.
pub struct HttpSource {
    sh: Arc<Shared>,
    pos: u64,
    len: u64,
}

impl Drop for HttpSource {
    fn drop(&mut self) {
        self.sh.st.lock().unwrap().closed = true;
        self.sh.cv.notify_all();
    }
}

fn request(url: &str, headers: &[(String, String)], from: u64, to: Option<u64>) -> net::Res<ureq::http::Response<ureq::Body>> {
    let mut req = net::media()
        .get(url)
        .header("Accept-Encoding", "identity")
        .header(
            "Range",
            &match to {
                Some(to) => format!("bytes={from}-{to}"),
                None => format!("bytes={from}-"),
            },
        );
    for (k, v) in headers {
        req = req.header(k.as_str(), v.as_str());
    }
    let res = req.call().map_err(|e| net::explain(url, e))?;
    let status = res.status().as_u16();
    if status == 403 || status == 410 {
        return Err(format!("{} · отказ ({status})", net::host(url)));
    }
    if !(200..300).contains(&status) {
        return Err(format!("{} · HTTP {status}", net::host(url)));
    }
    if status == 206 && span(url) == 1 {
        let range = res.headers().get("content-range").and_then(|v| v.to_str().ok());
        if !range.is_some_and(|r| r.starts_with(&format!("bytes {from}-"))) {
            return Err("YouTube вернул неверное смещение".into());
        }
    } else if from != 0 && status == 200 {
        return Err("Сервер проигнорировал смещение".into());
    }
    Ok(res)
}

fn total_of(res: &ureq::http::Response<ureq::Body>) -> Option<u64> {
    let h = res.headers();
    if let Some(range) = h.get("content-range").and_then(|v| v.to_str().ok()) {
        return range.rsplit('/').next().and_then(|t| t.trim().parse().ok());
    }
    h.get("content-length").and_then(|v| v.to_str().ok()).and_then(|v| v.parse().ok())
}

impl HttpSource {
    pub fn open(url: &str, headers: Vec<(String, String)>) -> net::Res<HttpSource> {
        let first = request(url, &headers, 0, Some(CHUNK * span(url) - 1))?;
        let ranged = first.status().as_u16() == 206;
        let len = total_of(&first).ok_or_else(|| format!("{}: не сказал размер файла", net::host(url)))?;
        if len == 0 {
            return Err(format!("{}: пустой файл", net::host(url)));
        }
        let n = len.div_ceil(CHUNK) as usize;
        let sh = Arc::new(Shared {
            st: Mutex::new(State { chunks: vec![None; n], len, want: 0, failed: None, closed: false, have: 0 }),
            cv: Condvar::new(),
        });
        let url = url.to_string();
        let worker = sh.clone();
        thread::Builder::new()
            .name("muse-http".into())
            .spawn(move || download(worker, url, headers, first, ranged))
            .map_err(|e| e.to_string())?;
        Ok(HttpSource { sh, pos: 0, len })
    }

    pub fn progress(&self) -> f32 {
        let st = self.sh.st.lock().unwrap();
        st.have as f32 / st.len.max(1) as f32
    }
}

/// Reads a body into consecutive pieces starting at piece [start]. Stops
/// early when the decoder wants a piece outside what this request covers.
fn fill(sh: &Shared, mut body: impl Read, start: usize, count: usize, len: u64, follow: bool) -> Result<(), String> {
    let mut i = start;
    while i < start + count {
        let size = (len - i as u64 * CHUNK).min(CHUNK) as usize;
        let mut buf = vec![0u8; size];
        let mut got = 0;
        while got < size {
            match body.read(&mut buf[got..]) {
                Ok(0) => return Err("связь оборвалась на середине файла".into()),
                Ok(k) => got += k,
                Err(e) if e.kind() == io::ErrorKind::Interrupted => {}
                Err(e) => return Err(e.to_string()),
            }
        }
        let mut st = sh.st.lock().unwrap();
        if st.closed {
            return Ok(());
        }
        if st.chunks[i].is_none() {
            st.have += size as u64;
            st.chunks[i] = Some(buf.into_boxed_slice());
        }
        let want = (st.want / CHUNK) as usize;
        drop(st);
        sh.cv.notify_all();
        i += 1;
        // A seek elsewhere: drop this request and go there.
        if follow && !(want >= start && want < start + count) {
            let st = sh.st.lock().unwrap();
            if st.chunks.get(want).is_some_and(|c| c.is_none()) {
                return Ok(());
            }
        }
    }
    Ok(())
}

fn download(sh: Arc<Shared>, url: String, headers: Vec<(String, String)>, first: ureq::http::Response<ureq::Body>, ranged: bool) {
    let len = sh.st.lock().unwrap().len;
    let n = len.div_ceil(CHUNK) as usize;
    if !ranged {
        // The server sends the whole file at once: read it in order.
        let mut first = first;
        let r = fill(&sh, first.body_mut().with_config().limit(u64::MAX).reader(), 0, n, len, false);
        if let Err(e) = r {
            sh.st.lock().unwrap().failed = Some(e);
            sh.cv.notify_all();
        }
        return;
    }
    let mut first = Some(first);
    let batch = span(&url) as usize;
    let mut errors = 0;
    loop {
        let start = {
            let st = sh.st.lock().unwrap();
            if st.closed {
                return;
            }
            let from = ((st.want / CHUNK) as usize).min(n - 1);
            match (from..n).chain(0..from).find(|&i| st.chunks[i].is_none()) {
                Some(i) => i,
                None => return,
            }
        };
        let mut count = 0;
        {
            let st = sh.st.lock().unwrap();
            while start + count < n && count < batch && st.chunks[start + count].is_none() {
                count += 1;
            }
        }
        let res = match first.take() {
            Some(r) if start == 0 => Ok(r),
            _ => {
                let to = ((start + count) as u64 * CHUNK).min(len) - 1;
                request(&url, &headers, start as u64 * CHUNK, Some(to))
            }
        };
        let r = res.and_then(|mut res| {
            fill(&sh, res.body_mut().with_config().limit(u64::MAX).reader(), start, count, len, true)
        });
        match r {
            Ok(()) => errors = 0,
            Err(e) => {
                errors += 1;
                if errors >= 4 {
                    sh.st.lock().unwrap().failed = Some(e);
                    sh.cv.notify_all();
                    return;
                }
                thread::sleep(Duration::from_millis(400 * errors));
            }
        }
    }
}

impl Read for HttpSource {
    fn read(&mut self, buf: &mut [u8]) -> io::Result<usize> {
        if self.pos >= self.len || buf.is_empty() {
            return Ok(0);
        }
        let i = (self.pos / CHUNK) as usize;
        let mut st = self.sh.st.lock().unwrap();
        st.want = self.pos;
        self.sh.cv.notify_all();
        loop {
            if let Some(chunk) = &st.chunks[i] {
                let off = (self.pos - i as u64 * CHUNK) as usize;
                let k = (chunk.len() - off).min(buf.len());
                buf[..k].copy_from_slice(&chunk[off..off + k]);
                self.pos += k as u64;
                return Ok(k);
            }
            if let Some(e) = &st.failed {
                return Err(io::Error::other(e.clone()));
            }
            if st.closed {
                return Err(io::Error::other("закрыто"));
            }
            st = self.sh.cv.wait_timeout(st, Duration::from_millis(500)).unwrap().0;
        }
    }
}

impl Seek for HttpSource {
    fn seek(&mut self, to: SeekFrom) -> io::Result<u64> {
        let p = match to {
            SeekFrom::Start(p) => p as i64,
            SeekFrom::End(d) => self.len as i64 + d,
            SeekFrom::Current(d) => self.pos as i64 + d,
        };
        if p < 0 {
            return Err(io::Error::new(io::ErrorKind::InvalidInput, "seek before start"));
        }
        self.pos = (p as u64).min(self.len);
        Ok(self.pos)
    }
}

impl MediaSource for HttpSource {
    fn is_seekable(&self) -> bool {
        true
    }
    fn byte_len(&self) -> Option<u64> {
        Some(self.len)
    }
}

// ------------------------------------------------------------------ HLS

struct HlsState {
    data: Vec<u8>,
    done: bool,
    failed: Option<String>,
    closed: bool,
}

/// An HLS playlist read as one file: the init segment (for MP4) and every
/// media segment, one after another. SoundCloud's are short, so they are
/// all fetched in the background while the song plays.
pub struct HlsSource {
    sh: Arc<(Mutex<HlsState>, Condvar)>,
    pos: u64,
}

impl Drop for HlsSource {
    fn drop(&mut self) {
        self.sh.0.lock().unwrap().closed = true;
        self.sh.1.notify_all();
    }
}

pub fn parse_m3u8(base: &str, text: &str) -> net::Res<(Option<String>, Vec<String>)> {
    let base = url::Url::parse(base).map_err(|e| e.to_string())?;
    let abs = |s: &str| base.join(s.trim()).map(|u| u.to_string()).map_err(|e| e.to_string());
    let mut init = None;
    let mut parts = vec![];
    for line in text.lines() {
        let line = line.trim();
        if line.is_empty() {
            continue;
        }
        if let Some(rest) = line.strip_prefix("#EXT-X-MAP:") {
            if let Some(u) = rest.split("URI=\"").nth(1).and_then(|r| r.split('"').next()) {
                init = Some(abs(u)?);
            }
        } else if line.starts_with("#EXT-X-KEY") && !line.contains("METHOD=NONE") {
            return Err("поток зашифрован (DRM)".into());
        } else if !line.starts_with('#') {
            parts.push(abs(line)?);
        }
    }
    if parts.is_empty() {
        return Err("пустой плейлист HLS".into());
    }
    Ok((init, parts))
}

impl HlsSource {
    pub fn open(url: &str) -> net::Res<HlsSource> {
        let text = net::get_text(url, &[])?;
        let (init, parts) = parse_m3u8(url, &text)?;
        let sh = Arc::new((Mutex::new(HlsState { data: vec![], done: false, failed: None, closed: false }), Condvar::new()));
        let w = sh.clone();
        thread::Builder::new()
            .name("muse-hls".into())
            .spawn(move || {
                for u in init.iter().chain(parts.iter()) {
                    let mut got = Err(String::new());
                    for attempt in 0..3 {
                        if w.0.lock().unwrap().closed {
                            return;
                        }
                        got = net::get_bytes(u, 64 * 1024 * 1024);
                        if got.is_ok() {
                            break;
                        }
                        thread::sleep(Duration::from_millis(300 * (attempt + 1)));
                    }
                    let mut st = w.0.lock().unwrap();
                    match got {
                        Ok(b) => st.data.extend_from_slice(&b),
                        Err(e) => {
                            st.failed = Some(e);
                            w.1.notify_all();
                            return;
                        }
                    }
                    w.1.notify_all();
                }
                w.0.lock().unwrap().done = true;
                w.1.notify_all();
            })
            .map_err(|e| e.to_string())?;
        Ok(HlsSource { sh, pos: 0 })
    }
}

impl Read for HlsSource {
    fn read(&mut self, buf: &mut [u8]) -> io::Result<usize> {
        let mut st = self.sh.0.lock().unwrap();
        loop {
            let have = st.data.len() as u64;
            if self.pos < have {
                let k = ((have - self.pos) as usize).min(buf.len());
                let p = self.pos as usize;
                buf[..k].copy_from_slice(&st.data[p..p + k]);
                self.pos += k as u64;
                return Ok(k);
            }
            if st.done {
                return Ok(0);
            }
            if let Some(e) = &st.failed {
                return Err(io::Error::other(e.clone()));
            }
            st = self.sh.1.wait_timeout(st, Duration::from_millis(500)).unwrap().0;
        }
    }
}

impl Seek for HlsSource {
    fn seek(&mut self, to: SeekFrom) -> io::Result<u64> {
        let mut st = self.sh.0.lock().unwrap();
        let p = match to {
            SeekFrom::Start(p) => p as i64,
            SeekFrom::Current(d) => self.pos as i64 + d,
            SeekFrom::End(d) => {
                // The end is only known when everything is here.
                while !st.done && st.failed.is_none() {
                    st = self.sh.1.wait_timeout(st, Duration::from_millis(500)).unwrap().0;
                }
                st.data.len() as i64 + d
            }
        };
        if p < 0 {
            return Err(io::Error::new(io::ErrorKind::InvalidInput, "seek before start"));
        }
        self.pos = p as u64;
        Ok(self.pos)
    }
}

impl MediaSource for HlsSource {
    fn is_seekable(&self) -> bool {
        true
    }
    fn byte_len(&self) -> Option<u64> {
        let st = self.sh.0.lock().unwrap();
        st.done.then_some(st.data.len() as u64)
    }
}
