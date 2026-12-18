//! The system's own player controls: the keyboard's media keys, the Windows
//! panel by the volume flyout (with the cover) and MPRIS on Linux.

use std::sync::mpsc::{self, Receiver};
use std::time::Duration;

use souvlaki::{MediaControlEvent, MediaControls, MediaMetadata, MediaPlayback, MediaPosition, PlatformConfig};

use crate::model::Track;

pub struct Media {
    controls: MediaControls,
    rx: Receiver<MediaControlEvent>,
    shown: Option<i64>,
    state: Option<(bool, u64)>,
}

impl Media {
    pub fn new(cc: &eframe::CreationContext) -> Option<Media> {
        if std::env::var("MUSE_NO_MEDIA_KEYS").is_ok() {
            return None;
        }
        #[cfg(windows)]
        let hwnd = {
            use raw_window_handle::{HasWindowHandle, RawWindowHandle};
            match cc.window_handle().ok()?.as_raw() {
                RawWindowHandle::Win32(h) => Some(h.hwnd.get() as *mut std::ffi::c_void),
                _ => return None,
            }
        };
        #[cfg(not(windows))]
        let hwnd = {
            // MPRIS lives on the session bus: without one there is nobody to tell.
            if std::env::var_os("DBUS_SESSION_BUS_ADDRESS").is_none() {
                return None;
            }
            None
        };
        let config = PlatformConfig { display_name: "Muse", dbus_name: "muse", hwnd };
        let mut controls = MediaControls::new(config).ok()?;
        let (tx, rx) = mpsc::channel();
        let ctx = cc.egui_ctx.clone();
        controls
            .attach(move |e| {
                let _ = tx.send(e);
                ctx.request_repaint();
            })
            .ok()?;
        Some(Media { controls, rx, shown: None, state: None })
    }

    pub fn events(&self) -> Vec<MediaControlEvent> {
        self.rx.try_iter().collect()
    }

    /// Tells the system what plays. Cheap to call every frame: only changes
    /// are passed on.
    pub fn show(&mut self, t: Option<&Track>, playing: bool, position: f64, length: f64) {
        let id = t.map(|t| t.id);
        if id != self.shown {
            self.shown = id;
            self.state = None;
            let meta = match t {
                Some(t) => MediaMetadata {
                    title: Some(&t.title),
                    artist: Some(&t.artist),
                    album: t.release_name.as_deref(),
                    cover_url: t.art.as_deref().filter(|a| a.starts_with("http")),
                    duration: (length > 0.0).then(|| Duration::from_secs_f64(length)),
                },
                None => MediaMetadata::default(),
            };
            let _ = self.controls.set_metadata(meta);
        }
        // The position is re-sent on play, pause and seeks, not as it runs.
        let state = (playing, (position / 5.0) as u64);
        let jumped = self.state.is_some_and(|(p, at)| p != playing || (!playing && at != state.1) || state.1 + 1 < at || at + 2 < state.1);
        if self.state.is_none() || jumped {
            self.state = Some(state);
            let progress = Some(MediaPosition(Duration::from_secs_f64(position.max(0.0))));
            let pb = if t.is_none() {
                MediaPlayback::Stopped
            } else if playing {
                MediaPlayback::Playing { progress }
            } else {
                MediaPlayback::Paused { progress }
            };
            let _ = self.controls.set_playback(pb);
        }
    }
}
