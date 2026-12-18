//! The audio engine: one thread decodes (symphonia), converts to stereo at
//! the output's rate and runs the equalizer; the sound card's callback takes
//! from a short ring. The output itself lives on its own thread, so that
//! headphones can be switched without stopping the song.

use std::collections::VecDeque;
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, AtomicU32, AtomicU64, Ordering};
use std::sync::mpsc::{self, Receiver, RecvTimeoutError, Sender};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::Duration;

use cpal::traits::{DeviceTrait, HostTrait, StreamTrait};
use cpal::{FromSample, SizedSample};
use symphonia::core::codecs::audio::{AudioDecoder, AudioDecoderOptions};
use symphonia::core::codecs::CodecParameters;
use symphonia::core::errors::Error as SymError;
use symphonia::core::formats::probe::Hint;
use symphonia::core::formats::{FormatOptions, FormatReader, SeekMode, SeekTo, TrackType};
use symphonia::core::io::{MediaSource, MediaSourceStream, MediaSourceStreamOptions};
use symphonia::core::meta::MetadataOptions;
use symphonia::core::units::{Time, TimeBase, Timestamp};

use super::eq::Equalizer;
use super::source::{HlsSource, HttpSource};

#[derive(Clone, Debug)]
pub enum Input {
    Url { url: String, headers: Vec<(String, String)>, hls: bool, hint: Option<String> },
    File(PathBuf),
}

#[derive(Debug)]
pub enum Event {
    Ready { id: u64, duration: Option<f64> },
    Ended { id: u64 },
    Failed { id: u64, error: String },
}

struct Ring {
    buf: VecDeque<f32>,
    /// Frames the sound card took since [base].
    played: u64,
    base: f64,
    id: u64,
    /// The decoder reached the end of the file.
    done: bool,
    ended: bool,
}

pub struct Shared {
    ring: Mutex<Ring>,
    pub paused: AtomicBool,
    volume: AtomicU32,
    out_rate: AtomicU32,
    eq: Mutex<[f32; 5]>,
    eq_version: AtomicU64,
    /// Playing, but the ring is empty: waiting for the network.
    pub starving: AtomicBool,
    device_lost: AtomicBool,
    pub device_name: Mutex<String>,
    pub device_error: Mutex<Option<String>>,
}

enum Cmd {
    Load { id: u64, input: Input, start: f64 },
    Opened { id: u64, result: Result<Box<Opened>, String> },
    Seek(f64),
    Stop,
}

struct Opened {
    reader: Box<dyn FormatReader>,
    decoder: Box<dyn AudioDecoder>,
    track: u32,
    tb: Option<TimeBase>,
    duration: Option<f64>,
}

#[derive(Clone)]
pub struct Engine {
    tx: Sender<Cmd>,
    out: Sender<Option<String>>,
    pub shared: Arc<Shared>,
}

impl Engine {
    pub fn start(device: Option<String>) -> (Engine, Receiver<Event>) {
        let shared = Arc::new(Shared {
            ring: Mutex::new(Ring { buf: VecDeque::new(), played: 0, base: 0.0, id: 0, done: false, ended: true }),
            paused: AtomicBool::new(true),
            volume: AtomicU32::new(0.8f32.to_bits()),
            out_rate: AtomicU32::new(48000),
            eq: Mutex::new([0.0; 5]),
            eq_version: AtomicU64::new(0),
            starving: AtomicBool::new(false),
            device_lost: AtomicBool::new(false),
            device_name: Mutex::new(String::new()),
            device_error: Mutex::new(None),
        });
        let (tx, rx) = mpsc::channel();
        let (etx, erx) = mpsc::channel();
        let (otx, orx) = mpsc::channel();
        let sh = shared.clone();
        thread::Builder::new().name("muse-output".into()).spawn(move || output_thread(sh, orx, device)).unwrap();
        let sh = shared.clone();
        let tx2 = tx.clone();
        thread::Builder::new().name("muse-decode".into()).spawn(move || decode_thread(sh, rx, tx2, etx)).unwrap();
        (Engine { tx, out: otx, shared }, erx)
    }

    pub fn load(&self, id: u64, input: Input, start: f64) {
        let _ = self.tx.send(Cmd::Load { id, input, start });
    }
    pub fn seek(&self, secs: f64) {
        let _ = self.tx.send(Cmd::Seek(secs.max(0.0)));
    }
    pub fn stop(&self) {
        let _ = self.tx.send(Cmd::Stop);
    }
    pub fn set_paused(&self, p: bool) {
        self.shared.paused.store(p, Ordering::Relaxed);
    }
    pub fn paused(&self) -> bool {
        self.shared.paused.load(Ordering::Relaxed)
    }
    pub fn set_volume(&self, v: f32) {
        self.shared.volume.store(v.clamp(0.0, 1.0).to_bits(), Ordering::Relaxed);
    }
    pub fn set_eq(&self, gains: [f32; 5]) {
        *self.shared.eq.lock().unwrap() = gains;
        self.shared.eq_version.fetch_add(1, Ordering::Relaxed);
    }
    pub fn set_device(&self, name: Option<String>) {
        let _ = self.out.send(name);
    }
    /// Seconds into the current song.
    pub fn position(&self) -> f64 {
        position(&self.shared)
    }
    pub fn buffering(&self) -> bool {
        self.shared.starving.load(Ordering::Relaxed)
    }
}

fn position(sh: &Shared) -> f64 {
    let r = sh.ring.lock().unwrap();
    r.base + r.played as f64 / sh.out_rate.load(Ordering::Relaxed).max(1) as f64
}

pub fn devices() -> Vec<String> {
    let host = cpal::default_host();
    let mut out = vec![];
    if let Ok(list) = host.output_devices() {
        for d in list {
            if let Ok(desc) = d.description() {
                let n = desc.name().to_string();
                if !out.contains(&n) {
                    out.push(n);
                }
            }
        }
    }
    out
}

// ------------------------------------------------------------------ output

fn output_thread(sh: Arc<Shared>, rx: Receiver<Option<String>>, mut want: Option<String>) {
    // Tests and machines without a sound card: a clock that plays into nothing.
    if std::env::var_os("MUSE_FAKE_OUTPUT").is_some() {
        sh.out_rate.store(48000, Ordering::Relaxed);
        *sh.device_name.lock().unwrap() = "Тестовый вывод".into();
        let mut buf = vec![0f32; 480 * 2];
        let start = std::time::Instant::now();
        let mut ticks = 0u64;
        loop {
            fill(&sh, &mut buf, 2);
            ticks += 1;
            let due = start + Duration::from_millis(ticks * 10);
            if let Some(wait) = due.checked_duration_since(std::time::Instant::now()) {
                thread::sleep(wait);
            }
            if let Err(mpsc::TryRecvError::Disconnected) = rx.try_recv() {
                return;
            }
        }
    }
    let mut stream: Option<cpal::Stream> = None;
    let mut rebuild = true;
    loop {
        if rebuild || sh.device_lost.swap(false, Ordering::Relaxed) {
            rebuild = false;
            drop(stream.take());
            match open_output(&sh, want.as_deref()) {
                Ok(s) => {
                    stream = Some(s);
                    *sh.device_error.lock().unwrap() = None;
                }
                Err(e) => {
                    *sh.device_error.lock().unwrap() = Some(e);
                    // Try again soon: a USB card may be coming back.
                    thread::sleep(Duration::from_secs(2));
                    rebuild = true;
                }
            }
        }
        match rx.recv_timeout(Duration::from_millis(400)) {
            Ok(name) => {
                want = name;
                rebuild = true;
            }
            Err(RecvTimeoutError::Timeout) => {}
            Err(RecvTimeoutError::Disconnected) => return,
        }
    }
}

fn open_output(sh: &Arc<Shared>, name: Option<&str>) -> Result<cpal::Stream, String> {
    let host = cpal::default_host();
    let mut device = None;
    if let Some(name) = name {
        if let Ok(list) = host.output_devices() {
            device = list.into_iter().find(|d| d.description().map(|x| x.name() == name).unwrap_or(false));
        }
    }
    let device = match device.or_else(|| host.default_output_device()) {
        Some(d) => d,
        None => return Err("Нет устройства вывода звука".into()),
    };
    let label = device.description().map(|d| d.name().to_string()).unwrap_or_default();
    let config = device.default_output_config().map_err(|e| format!("{label}: {e}"))?;
    let format = config.sample_format();
    let config: cpal::StreamConfig = config.into();
    let rate = config.sample_rate;
    sh.out_rate.store(rate, Ordering::Relaxed);
    *sh.device_name.lock().unwrap() = label.clone();
    let s = match format {
        cpal::SampleFormat::F32 => build::<f32>(&device, &config, sh.clone()),
        cpal::SampleFormat::I16 => build::<i16>(&device, &config, sh.clone()),
        cpal::SampleFormat::U16 => build::<u16>(&device, &config, sh.clone()),
        cpal::SampleFormat::I32 => build::<i32>(&device, &config, sh.clone()),
        cpal::SampleFormat::F64 => build::<f64>(&device, &config, sh.clone()),
        other => return Err(format!("{label}: формат {other} не поддерживается")),
    }
    .map_err(|e| format!("{label}: {e}"))?;
    s.play().map_err(|e| format!("{label}: {e}"))?;
    Ok(s)
}

fn build<T: SizedSample + FromSample<f32> + Send + 'static>(
    device: &cpal::Device,
    config: &cpal::StreamConfig,
    sh: Arc<Shared>,
) -> Result<cpal::Stream, cpal::Error> {
    let ch = config.channels as usize;
    let lost = sh.clone();
    device.build_output_stream(
        *config,
        move |out: &mut [T], _| fill(&sh, out, ch),
        move |err: cpal::Error| {
            match err.kind() {
                cpal::ErrorKind::Xrun | cpal::ErrorKind::RealtimeDenied => {}
                _ => lost.device_lost.store(true, Ordering::Relaxed),
            }
        },
        None,
    )
}

fn fill<T: SizedSample + FromSample<f32>>(sh: &Shared, out: &mut [T], ch: usize) {
    let v = f32::from_bits(sh.volume.load(Ordering::Relaxed));
    let gain = v * v;
    let paused = sh.paused.load(Ordering::Relaxed);
    let mut r = match sh.ring.lock() {
        Ok(r) => r,
        Err(_) => return,
    };
    let mut starving = false;
    for frame in out.chunks_mut(ch) {
        let (l, rr) = if paused {
            (0.0, 0.0)
        } else if r.buf.len() >= 2 {
            r.played += 1;
            (r.buf.pop_front().unwrap(), r.buf.pop_front().unwrap())
        } else {
            starving = !r.done;
            (0.0, 0.0)
        };
        let (l, rr) = ((l * gain).clamp(-1.0, 1.0), (rr * gain).clamp(-1.0, 1.0));
        match ch {
            1 => frame[0] = T::from_sample((l + rr) * 0.5),
            _ => {
                frame[0] = T::from_sample(l);
                frame[1] = T::from_sample(rr);
                for x in frame.iter_mut().skip(2) {
                    *x = T::from_sample(0.0);
                }
            }
        }
    }
    drop(r);
    sh.starving.store(starving, Ordering::Relaxed);
}

// ------------------------------------------------------------------ decode

fn open(input: Input) -> Result<Box<Opened>, String> {
    let mut hint = Hint::new();
    let source: Box<dyn MediaSource> = match input {
        Input::File(p) => {
            if let Some(ext) = p.extension().and_then(|e| e.to_str()) {
                hint.with_extension(ext);
            }
            Box::new(std::fs::File::open(&p).map_err(|e| format!("{}: {e}", p.display()))?)
        }
        Input::Url { url, headers, hls, hint: h } => {
            if let Some(h) = h {
                hint.with_extension(&h);
            }
            if hls {
                Box::new(HlsSource::open(&url)?)
            } else {
                Box::new(HttpSource::open(&url, headers)?)
            }
        }
    };
    let mss = MediaSourceStream::new(source, MediaSourceStreamOptions::default());
    let reader = symphonia::default::get_probe()
        .probe(&hint, mss, FormatOptions::default(), MetadataOptions::default())
        .map_err(|e| format!("не тот формат: {e}"))?;
    let track = reader
        .default_track(TrackType::Audio)
        .ok_or_else(|| "в файле нет звука".to_string())?;
    let params = match &track.codec_params {
        Some(CodecParameters::Audio(p)) => p.clone(),
        _ => return Err("в файле нет звука".into()),
    };
    let tb = track.time_base;
    let duration = match (tb, track.num_frames, track.duration) {
        (Some(tb), Some(n), _) => tb.calc_time(Timestamp::new(n as i64)).map(|t| t.as_secs_f64()),
        (Some(tb), None, Some(d)) => tb.calc_duration(d).map(|t| t.as_secs_f64()),
        _ => None,
    };
    let id = track.id;
    let decoder = symphonia::default::get_codecs()
        .make_audio_decoder(&params, &AudioDecoderOptions::default())
        .map_err(|e| format!("кодек не поддерживается: {e}"))?;
    Ok(Box::new(Opened { reader, decoder, track: id, tb, duration }))
}

/// Cubic interpolation from the song's rate to the sound card's.
struct Resampler {
    step: f64,
    pos: f64,
    buf: Vec<[f32; 2]>,
}

impl Resampler {
    fn new(from: u32, to: u32) -> Self {
        Resampler { step: from as f64 / to as f64, pos: 0.0, buf: vec![[0.0; 2]] }
    }

    fn run(&mut self, input: &[f32], out: &mut Vec<f32>) {
        if (self.step - 1.0).abs() < 1e-9 {
            out.extend_from_slice(input);
            return;
        }
        self.buf.extend(input.chunks_exact(2).map(|f| [f[0], f[1]]));
        while (self.pos as usize) + 3 < self.buf.len() {
            let i = self.pos as usize;
            let t = (self.pos - i as f64) as f32;
            for c in 0..2 {
                let (y0, y1, y2, y3) = (self.buf[i][c], self.buf[i + 1][c], self.buf[i + 2][c], self.buf[i + 3][c]);
                let a = -0.5 * y0 + 1.5 * y1 - 1.5 * y2 + 0.5 * y3;
                let b = y0 - 2.5 * y1 + 2.0 * y2 - 0.5 * y3;
                let cc = -0.5 * y0 + 0.5 * y2;
                out.push(((a * t + b) * t + cc) * t + y1);
            }
            self.pos += self.step;
        }
        let k = (self.pos as usize).min(self.buf.len());
        self.buf.drain(..k);
        self.pos -= k as f64;
    }
}

struct Current {
    id: u64,
    o: Box<Opened>,
    rate: u32,
    out_rate: u32,
    resampler: Resampler,
    eq: Equalizer,
    eq_version: u64,
    eof: bool,
    pcm: Vec<f32>,
    stereo: Vec<f32>,
    res: Vec<f32>,
    /// Frames to drop after an accurate seek lands early.
    skip: u64,
    errors: u32,
}

fn decode_thread(sh: Arc<Shared>, rx: Receiver<Cmd>, tx: Sender<Cmd>, events: Sender<Event>) {
    let mut cur: Option<Current> = None;
    let mut pending: Option<(u64, f64)> = None;
    loop {
        let out_rate = sh.out_rate.load(Ordering::Relaxed);
        let full = sh.ring.lock().unwrap().buf.len() as u32 >= out_rate * 2 * 3 / 4;
        let busy = cur.as_ref().is_some_and(|c| !c.eof) && !full;
        let cmd = if busy {
            rx.try_recv().ok()
        } else {
            match rx.recv_timeout(Duration::from_millis(15)) {
                Ok(c) => Some(c),
                Err(RecvTimeoutError::Timeout) => None,
                Err(RecvTimeoutError::Disconnected) => return,
            }
        };
        match cmd {
            Some(Cmd::Load { id, input, start }) => {
                cur = None;
                reset(&sh, id, start);
                pending = Some((id, start));
                let tx = tx.clone();
                thread::Builder::new()
                    .name("muse-open".into())
                    .spawn(move || {
                        let result = open(input);
                        let _ = tx.send(Cmd::Opened { id, result });
                    })
                    .unwrap();
            }
            Some(Cmd::Opened { id, result }) => {
                let Some((want, start)) = pending else { continue };
                if want != id {
                    continue;
                }
                pending = None;
                match result {
                    Ok(o) => {
                        let rate = match &o.decoder.codec_params().sample_rate {
                            Some(r) => *r,
                            None => 44100,
                        };
                        let duration = o.duration;
                        let mut c = Current {
                            id,
                            o,
                            rate,
                            out_rate,
                            resampler: Resampler::new(rate, out_rate),
                            eq: Equalizer::new(),
                            eq_version: u64::MAX,
                            eof: false,
                            pcm: vec![],
                            stereo: vec![],
                            res: vec![],
                            skip: 0,
                            errors: 0,
                        };
                        if start > 0.5 {
                            seek(&sh, &mut c, start);
                        }
                        cur = Some(c);
                        let _ = events.send(Event::Ready { id, duration });
                    }
                    Err(error) => {
                        let _ = events.send(Event::Failed { id, error });
                    }
                }
            }
            Some(Cmd::Seek(t)) => {
                if let Some(c) = cur.as_mut() {
                    seek(&sh, c, t);
                } else if let Some((_, start)) = pending.as_mut() {
                    *start = t;
                    let id = sh.ring.lock().unwrap().id;
                    reset(&sh, id, t);
                }
            }
            Some(Cmd::Stop) => {
                cur = None;
                pending = None;
                let id = sh.ring.lock().unwrap().id;
                reset(&sh, id, 0.0);
                sh.ring.lock().unwrap().ended = true;
            }
            None => {}
        }

        if let Some(c) = cur.as_mut() {
            if c.out_rate != out_rate {
                // Another sound card: start again from here at its rate.
                c.out_rate = out_rate;
                c.resampler = Resampler::new(c.rate, out_rate);
                c.eq_version = u64::MAX;
                let at = position(&sh);
                seek(&sh, c, at);
            }
            let v = sh.eq_version.load(Ordering::Relaxed);
            if v != c.eq_version {
                c.eq_version = v;
                let g = *sh.eq.lock().unwrap();
                c.eq.set(g, out_rate as f32);
            }
            if busy && !c.eof {
                if let Err(e) = step(&sh, c) {
                    let _ = events.send(Event::Failed { id: c.id, error: e });
                    cur = None;
                    continue;
                }
            }
        }

        // The end, once the sound card has played everything.
        let mut r = sh.ring.lock().unwrap();
        if r.done && !r.ended && r.buf.is_empty() {
            r.ended = true;
            let id = r.id;
            drop(r);
            let _ = events.send(Event::Ended { id });
        }
    }
}

fn reset(sh: &Shared, id: u64, base: f64) {
    let mut r = sh.ring.lock().unwrap();
    r.buf.clear();
    r.played = 0;
    r.base = base;
    r.id = id;
    r.done = false;
    r.ended = false;
}

fn seek(sh: &Shared, c: &mut Current, t: f64) {
    let to = SeekTo::Time { time: Time::try_from_secs_f64(t.max(0.0)).unwrap_or(Time::ZERO), track_id: Some(c.o.track) };
    let id = c.id;
    match c.o.reader.seek(SeekMode::Accurate, to) {
        Ok(done) => {
            c.o.decoder.reset();
            c.resampler = Resampler::new(c.rate, c.out_rate);
            c.eof = false;
            let (actual, skip) = match c.o.tb {
                Some(tb) => {
                    let actual = tb.calc_time(done.actual_ts).map(|x| x.as_secs_f64()).unwrap_or(t);
                    let req = tb.calc_time(done.required_ts).map(|x| x.as_secs_f64()).unwrap_or(t);
                    let gap = (req - actual).max(0.0);
                    (actual + gap, (gap * c.rate as f64) as u64)
                }
                None => (t, 0),
            };
            c.skip = skip;
            reset(sh, id, actual);
        }
        Err(_) => {
            // Past the end, or the file cannot seek: leave it as it is.
        }
    }
}

/// Decodes one packet into the ring.
fn step(sh: &Shared, c: &mut Current) -> Result<(), String> {
    let packet = match c.o.reader.next_packet() {
        Ok(Some(p)) => p,
        Ok(None) => {
            c.eof = true;
            sh.ring.lock().unwrap().done = true;
            return Ok(());
        }
        Err(SymError::ResetRequired) => {
            c.o.decoder.reset();
            return Ok(());
        }
        Err(SymError::IoError(e)) if e.kind() == std::io::ErrorKind::UnexpectedEof => {
            c.eof = true;
            sh.ring.lock().unwrap().done = true;
            return Ok(());
        }
        Err(e) => return Err(format!("чтение: {e}")),
    };
    if packet.track_id != c.o.track {
        return Ok(());
    }
    let decoded = match c.o.decoder.decode(&packet) {
        Ok(d) => d,
        Err(SymError::DecodeError(_)) => {
            c.errors += 1;
            if c.errors > 200 {
                return Err("файл повреждён".into());
            }
            return Ok(());
        }
        Err(e) => return Err(format!("декодер: {e}")),
    };
    let chans = decoded.spec().channels().count().max(1);
    decoded.copy_to_vec_interleaved(&mut c.pcm);
    c.stereo.clear();
    for f in c.pcm.chunks_exact(chans) {
        match chans {
            1 => c.stereo.extend_from_slice(&[f[0], f[0]]),
            _ => c.stereo.extend_from_slice(&[f[0], f[1]]),
        }
    }
    if c.skip > 0 {
        let frames = (c.stereo.len() / 2) as u64;
        let drop_n = c.skip.min(frames);
        c.stereo.drain(..(drop_n as usize * 2));
        c.skip -= drop_n;
    }
    c.res.clear();
    c.resampler.run(&c.stereo, &mut c.res);
    c.eq.process(&mut c.res);
    let mut r = sh.ring.lock().unwrap();
    if r.id == c.id {
        r.buf.extend(c.res.iter());
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn resampler_keeps_length_and_tone() {
        let mut r = Resampler::new(44100, 48000);
        let input: Vec<f32> = (0..44100).flat_map(|i| {
            let v = (i as f32 * 440.0 * 2.0 * std::f32::consts::PI / 44100.0).sin();
            [v, v]
        }).collect();
        let mut out = vec![];
        r.run(&input, &mut out);
        let frames = out.len() / 2;
        assert!((frames as i64 - 48000).abs() < 10, "{frames}");
        // Zero crossings: 880 a second for 440 Hz.
        let z = out.chunks(2).collect::<Vec<_>>().windows(2).filter(|w| (w[0][0] < 0.0) != (w[1][0] < 0.0)).count();
        assert!((z as i64 - 880).abs() < 6, "{z}");
    }
}

#[cfg(test)]
mod probe_tests {
    #[test]
    fn decode_local_mp3() {
        let p = std::env::var("MUSE_TEST_FILE").unwrap_or_default();
        if p.is_empty() { return; }
        let mut o = super::open(super::Input::File(p.into())).unwrap();
        let mut frames = 0usize;
        for _ in 0..50 {
            match o.reader.next_packet() {
                Ok(Some(pk)) => { let d = o.decoder.decode(&pk); match d { Ok(b) => frames += b.frames(), Err(e) => println!("dec err {e}") } }
                other => { println!("packet {:?}", other.map(|x| x.is_some())); break; }
            }
        }
        println!("frames {frames}");
        assert!(frames > 0);
    }
}
