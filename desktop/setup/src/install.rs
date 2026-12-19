//! What setup and uninstall actually do: unpack Muse from the payload glued
//! to the end of this exe, make shortcuts, tell Windows about Muse, and undo
//! all of it.
//!
//! The payload: `[setup exe][tar.xz][manifest json][json len u64][tar.xz len u64][MUSEPAK1]`.
//! The uninstaller is the same exe cut before the payload.

use std::fs::File;
use std::io::{Read, Seek, SeekFrom};
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};
use std::time::Duration;

use serde::Deserialize;

pub const MAGIC: &[u8; 8] = b"MUSEPAK1";
#[cfg(windows)]
pub const PUBLISHER: &str = "Comaru | Code";
pub const UNINSTALLER: &str = "uninstall.exe";
/// What setup puts in the folder, and all that uninstall takes away.
const OURS: [&str; 4] = ["Muse.exe", "README.md", "muse-pack", UNINSTALLER];
#[cfg(windows)]
const KEY: &str = r"Software\Microsoft\Windows\CurrentVersion\Uninstall\Muse";
/// Where the Inno Setup installer of 1.16.7 registered itself.
#[cfg(windows)]
const OLD_KEY: &str = r"Software\Microsoft\Windows\CurrentVersion\Uninstall\{6F1B2C4E-7A3D-4E8B-9C51-4D0E2A7B9F13}_is1";
#[cfg(windows)]
const AUDIO: [&str; 7] = [".mp3", ".flac", ".m4a", ".aac", ".ogg", ".opus", ".wav"];

#[derive(Deserialize, Clone, Debug)]
pub struct Manifest {
    pub version: String,
    /// Bytes once unpacked.
    pub size: u64,
}

#[derive(Clone, Debug)]
pub struct Payload {
    pub manifest: Manifest,
    /// Where the exe ends and the tar.xz starts.
    pub start: u64,
    pub len: u64,
    pub path: PathBuf,
}

pub fn payload() -> Option<Payload> {
    let path = std::env::current_exe().ok()?;
    let mut f = File::open(&path).ok()?;
    let total = f.metadata().ok()?.len();
    if total < 24 {
        return None;
    }
    let mut foot = [0u8; 24];
    f.seek(SeekFrom::End(-24)).ok()?;
    f.read_exact(&mut foot).ok()?;
    if &foot[16..] != MAGIC {
        return None;
    }
    let json_len = u64::from_le_bytes(foot[0..8].try_into().ok()?);
    let len = u64::from_le_bytes(foot[8..16].try_into().ok()?);
    let json_at = total.checked_sub(24 + json_len)?;
    let start = json_at.checked_sub(len)?;
    let mut json = vec![0u8; json_len as usize];
    f.seek(SeekFrom::Start(json_at)).ok()?;
    f.read_exact(&mut json).ok()?;
    let manifest = serde_json::from_slice(&json).ok()?;
    Some(Payload { manifest, start, len, path })
}

#[derive(Clone, Debug)]
pub struct Options {
    pub dir: PathBuf,
    pub desktop: bool,
    pub assoc_muse: bool,
    pub assoc_audio: bool,
    pub launch: bool,
}

#[derive(Default, Debug)]
pub struct Progress {
    pub frac: f32,
    pub step: String,
    pub done: bool,
    pub error: Option<String>,
}

pub type Shared = Arc<Mutex<Progress>>;

fn set(p: &Shared, frac: f32, step: &str) {
    let mut g = p.lock().unwrap();
    g.frac = frac;
    g.step = step.to_string();
}

/// A Muse already here: where, and which.
#[derive(Clone, Debug)]
pub struct Installed {
    pub dir: PathBuf,
    pub version: String,
}

pub fn installed() -> Option<Installed> {
    #[cfg(windows)]
    {
        use winreg::enums::HKEY_CURRENT_USER;
        let hk = winreg::RegKey::predef(HKEY_CURRENT_USER);
        for key in [KEY, OLD_KEY] {
            if let Ok(k) = hk.open_subkey(key) {
                let dir: String = k.get_value("InstallLocation").unwrap_or_default();
                let version: String = k.get_value("DisplayVersion").unwrap_or_default();
                if !dir.is_empty() {
                    return Some(Installed { dir: PathBuf::from(dir.trim_end_matches('\\')), version });
                }
            }
        }
        None
    }
    #[cfg(not(windows))]
    {
        let dir = PathBuf::from(std::env::var_os("MUSE_SETUP_DIR")?);
        let version = std::fs::read_to_string(dir.join(".version")).ok()?;
        Some(Installed { dir, version: version.trim().to_string() })
    }
}

pub fn default_dir() -> PathBuf {
    if let Some(i) = installed() {
        return i.dir;
    }
    if let Some(d) = std::env::var_os("MUSE_SETUP_DIR") {
        return PathBuf::from(d);
    }
    dirs::data_local_dir().unwrap_or_else(|| PathBuf::from(".")).join("Programs").join("Muse")
}

/// A folder picked in the dialog: Muse goes in a "Muse" folder inside it,
/// so uninstall never has a whole Desktop to clean.
pub fn in_folder(picked: &Path) -> PathBuf {
    if picked.file_name().is_some_and(|n| n.to_string_lossy().eq_ignore_ascii_case("muse")) {
        picked.to_path_buf()
    } else {
        picked.join("Muse")
    }
}

/// Muse's own data: library, playlists, settings.
pub fn data_dir() -> Option<PathBuf> {
    dirs::data_dir().map(|d| d.join(if cfg!(target_os = "linux") { "muse" } else { "Muse" }))
}

/// Counts what the decompressor has read, for the progress line.
struct Counting<R> {
    inner: R,
    read: u64,
    total: u64,
    p: Shared,
    from: f32,
    to: f32,
}

impl<R: Read> Read for Counting<R> {
    fn read(&mut self, buf: &mut [u8]) -> std::io::Result<usize> {
        let n = self.inner.read(buf)?;
        self.read += n as u64;
        if self.total > 0 {
            let f = self.from + (self.to - self.from) * (self.read as f32 / self.total as f32).min(1.0);
            self.p.lock().unwrap().frac = f;
        }
        Ok(n)
    }
}

pub fn install(pay: &Payload, o: &Options, p: &Shared) -> Result<(), String> {
    set(p, 0.01, "Закрываю Muse, если он открыт");
    stop_muse();
    #[cfg(windows)]
    remove_inno(p);
    set(p, 0.04, "Распаковываю Muse");
    std::fs::create_dir_all(&o.dir).map_err(|e| format!("Не создаётся папка {}: {e}", o.dir.display()))?;
    let mut f = File::open(&pay.path).map_err(|e| e.to_string())?;
    f.seek(SeekFrom::Start(pay.start)).map_err(|e| e.to_string())?;
    let mut reader = std::io::BufReader::with_capacity(1 << 16, Counting { inner: f.take(pay.len), read: 0, total: pay.len, p: p.clone(), from: 0.04, to: 0.72 });
    let mut tar = Vec::with_capacity(pay.manifest.size as usize + 1024);
    lzma_rs::xz_decompress(&mut reader, &mut tar).map_err(|e| format!("Установщик повреждён: {e:?}"))?;
    // Entries are read one after another: each one's data before the next.
    let n = tar::Archive::new(std::io::Cursor::new(&tar)).entries().map_err(|e| e.to_string())?.count().max(1);
    let mut archive = tar::Archive::new(std::io::Cursor::new(&tar));
    let mut written = 0u64;
    for (i, e) in archive.entries().map_err(|e| e.to_string())?.enumerate() {
        let mut e = e.map_err(|e| e.to_string())?;
        let name = e.path().map(|p| p.to_string_lossy().to_string()).unwrap_or_default();
        let want = e.header().size().unwrap_or(0);
        set(p, 0.72 + 0.14 * (i as f32 / n as f32), &format!("Кладу {}", name.trim_end_matches('/')));
        let mut tries = 0;
        loop {
            match e.unpack_in(&o.dir) {
                Ok(_) => break,
                // Muse still letting go of its own file.
                Err(_) if tries < 10 => {
                    tries += 1;
                    std::thread::sleep(Duration::from_millis(300));
                }
                Err(err) => return Err(format!("Не записался {name}: {err}")),
            }
        }
        // What landed on disk is what was packed.
        let got = std::fs::metadata(o.dir.join(&name)).map(|m| if m.is_file() { m.len() } else { want }).unwrap_or(u64::MAX);
        if got != want {
            return Err(format!("{name} записался не целиком ({got} из {want} байт)"));
        }
        written += want;
    }
    if written == 0 {
        return Err("Установщик пустой — внутри нет Muse".into());
    }
    // The uninstaller: this very exe, without the payload.
    set(p, 0.87, "Кладу деинсталлятор");
    let mut me = File::open(&pay.path).map_err(|e| e.to_string())?;
    let mut out = File::create(o.dir.join(UNINSTALLER)).map_err(|e| format!("Не записался деинсталлятор: {e}"))?;
    std::io::copy(&mut (&mut me).take(pay.start), &mut out).map_err(|e| e.to_string())?;
    drop(out);
    #[cfg(not(windows))]
    let _ = std::fs::write(o.dir.join(".version"), &pay.manifest.version);
    set(p, 0.91, "Создаю ярлыки");
    shortcuts(o)?;
    set(p, 0.95, "Знакомлю Windows с Muse");
    register(o, &pay.manifest)?;
    set(p, 1.0, "Готово");
    p.lock().unwrap().done = true;
    Ok(())
}

pub fn uninstall(dir: &Path, wipe: bool, p: &Shared) -> Result<(), String> {
    set(p, 0.05, "Закрываю Muse, если он открыт");
    stop_muse();
    set(p, 0.2, "Убираю ярлыки");
    for l in links() {
        let _ = std::fs::remove_file(l);
    }
    set(p, 0.35, "Чищу реестр");
    unregister();
    set(p, 0.5, "Удаляю файлы");
    let me = std::env::current_exe().ok().and_then(|e| e.canonicalize().ok());
    let mut failed = vec![];
    for (i, name) in OURS.iter().enumerate() {
        set(p, 0.5 + 0.3 * (i as f32 / OURS.len() as f32), &format!("Удаляю {name}"));
        let path = dir.join(name);
        if path.canonicalize().ok() == me && me.is_some() {
            continue; // goes once the window closes
        }
        let r = if path.is_dir() { std::fs::remove_dir_all(&path) } else if path.exists() { std::fs::remove_file(&path) } else { Ok(()) };
        if r.is_err() {
            failed.push(name.to_string());
        }
    }
    let _ = std::fs::remove_file(dir.join(".version"));
    let _ = std::fs::remove_file(dir.join("unins000.exe"));
    let _ = std::fs::remove_file(dir.join("unins000.dat"));
    if wipe {
        set(p, 0.88, "Стираю медиатеку");
        if let Some(d) = data_dir() {
            let _ = std::fs::remove_dir_all(d);
        }
    }
    let _ = std::fs::remove_dir(dir);
    set(p, 1.0, "Готово");
    p.lock().unwrap().done = true;
    if failed.is_empty() {
        Ok(())
    } else {
        Err(format!("Не удалилось: {}", failed.join(", ")))
    }
}

/// After the uninstaller's window has closed: the exe and its folder go too.
pub fn delete_self_later(dir: &Path) {
    let Ok(me) = std::env::current_exe() else { return };
    if me.parent() != Some(dir) {
        return;
    }
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        let cmd = format!("ping 127.0.0.1 -n 3 > nul & del /f /q \"{}\" & rmdir \"{}\"", me.display(), dir.display());
        // cmd reads its own quotes, not the ones Rust would escape: pass the line raw.
        let _ = std::process::Command::new("cmd.exe").arg("/C").raw_arg(format!("\"{cmd}\"")).creation_flags(0x0800_0000).current_dir(std::env::temp_dir()).spawn();
    }
    #[cfg(not(windows))]
    {
        let _ = std::fs::remove_file(&me);
        let _ = std::fs::remove_dir(dir);
    }
}

pub fn launch(dir: &Path) {
    let _ = std::process::Command::new(dir.join("Muse.exe")).current_dir(dir).spawn();
}

fn stop_muse() {
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        let r = std::process::Command::new("taskkill").args(["/f", "/t", "/im", "Muse.exe"]).creation_flags(0x0800_0000).output();
        if r.is_ok_and(|o| o.status.success()) {
            std::thread::sleep(Duration::from_millis(600));
        }
    }
}

/// 1.16.7 came with an Inno Setup installer: that one goes first, quietly,
/// leaving the library where it is.
#[cfg(windows)]
fn remove_inno(p: &Shared) {
    use winreg::enums::HKEY_CURRENT_USER;
    let hk = winreg::RegKey::predef(HKEY_CURRENT_USER);
    let Ok(k) = hk.open_subkey(OLD_KEY) else { return };
    let cmd: String = k.get_value("UninstallString").unwrap_or_default();
    let exe = cmd.trim().trim_matches('"').to_string();
    if exe.is_empty() || !Path::new(&exe).exists() {
        let _ = hk.delete_subkey_all(OLD_KEY);
        return;
    }
    set(p, 0.02, "Убираю старый установщик 1.16.7");
    let _ = std::process::Command::new(&exe).args(["/VERYSILENT", "/SUPPRESSMSGBOXES", "/NORESTART"]).status();
    // It hands over to a copy of itself: wait for that one to finish.
    for _ in 0..60 {
        if hk.open_subkey(OLD_KEY).is_err() {
            break;
        }
        std::thread::sleep(Duration::from_millis(500));
    }
}

fn links() -> Vec<PathBuf> {
    let mut v = vec![];
    if let Some(d) = dirs::data_dir() {
        v.push(d.join(r"Microsoft\Windows\Start Menu\Programs\Muse.lnk"));
    }
    if let Some(d) = dirs::desktop_dir() {
        v.push(d.join("Muse.lnk"));
    }
    v
}

fn shortcuts(o: &Options) -> Result<(), String> {
    #[cfg(windows)]
    {
        let exe = o.dir.join("Muse.exe");
        let all = links();
        for (i, path) in all.iter().enumerate() {
            let desktop = i == 1;
            if desktop && !o.desktop {
                let _ = std::fs::remove_file(path);
                continue;
            }
            if let Some(parent) = path.parent() {
                let _ = std::fs::create_dir_all(parent);
            }
            let mut l = mslnk::ShellLink::new(&exe).map_err(|e| format!("Ярлык: {e}"))?;
            l.set_working_dir(Some(o.dir.display().to_string()));
            l.set_icon_location(Some(exe.display().to_string()));
            l.set_name(Some("Muse — музыка отовсюду".to_string()));
            l.create_lnk(path).map_err(|e| format!("Ярлык {}: {e}", path.display()))?;
        }
    }
    #[cfg(not(windows))]
    let _ = o;
    Ok(())
}

#[cfg(windows)]
fn dir_size(p: &Path) -> u64 {
    let Ok(rd) = std::fs::read_dir(p) else { return 0 };
    rd.flatten()
        .map(|e| {
            let m = e.metadata();
            if m.as_ref().is_ok_and(|m| m.is_dir()) {
                dir_size(&e.path())
            } else {
                m.map(|m| m.len()).unwrap_or(0)
            }
        })
        .sum()
}

fn register(o: &Options, m: &Manifest) -> Result<(), String> {
    #[cfg(windows)]
    {
        use winreg::enums::HKEY_CURRENT_USER;
        let hk = winreg::RegKey::predef(HKEY_CURRENT_USER);
        let err = |e: std::io::Error| format!("Реестр: {e}");
        let dir = o.dir.display().to_string();
        let exe = o.dir.join("Muse.exe").display().to_string();
        let open = format!("\"{exe}\" \"%1\"");
        let un = o.dir.join(UNINSTALLER).display().to_string();
        let (k, _) = hk.create_subkey(KEY).map_err(err)?;
        k.set_value("DisplayName", &"Muse").map_err(err)?;
        k.set_value("DisplayVersion", &m.version).map_err(err)?;
        k.set_value("Publisher", &PUBLISHER).map_err(err)?;
        k.set_value("DisplayIcon", &format!("{exe},0")).map_err(err)?;
        k.set_value("InstallLocation", &dir).map_err(err)?;
        k.set_value("UninstallString", &format!("\"{un}\"")).map_err(err)?;
        k.set_value("QuietUninstallString", &format!("\"{un}\" --silent")).map_err(err)?;
        k.set_value("URLInfoAbout", &"https://github.com/comarucode/muse").map_err(err)?;
        k.set_value("NoModify", &1u32).map_err(err)?;
        k.set_value("NoRepair", &1u32).map_err(err)?;
        k.set_value("EstimatedSize", &((dir_size(&o.dir) / 1024) as u32)).map_err(err)?;
        let today = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map(|d| d.as_secs()).unwrap_or(0);
        k.set_value("InstallDate", &ymd(today)).map_err(err)?;
        let (a, _) = hk.create_subkey(r"Software\Microsoft\Windows\CurrentVersion\App Paths\Muse.exe").map_err(err)?;
        a.set_value("", &exe).map_err(err)?;
        a.set_value("Path", &dir).map_err(err)?;
        let (app, _) = hk.create_subkey(r"Software\Classes\Applications\Muse.exe").map_err(err)?;
        app.set_value("FriendlyAppName", &"Muse").map_err(err)?;
        let (c, _) = hk.create_subkey(r"Software\Classes\Applications\Muse.exe\shell\open\command").map_err(err)?;
        c.set_value("", &open).map_err(err)?;
        let (types, _) = hk.create_subkey(r"Software\Classes\Applications\Muse.exe\SupportedTypes").map_err(err)?;
        // A file kind of Muse's own: name, icon, what opens it.
        let progid = |id: &str, name: &str| -> Result<(), String> {
            let (k, _) = hk.create_subkey(format!(r"Software\Classes\{id}")).map_err(err)?;
            k.set_value("", &name).map_err(err)?;
            let (i, _) = hk.create_subkey(format!(r"Software\Classes\{id}\DefaultIcon")).map_err(err)?;
            i.set_value("", &format!("{exe},0")).map_err(err)?;
            let (c, _) = hk.create_subkey(format!(r"Software\Classes\{id}\shell\open\command")).map_err(err)?;
            c.set_value("", &open).map_err(err)?;
            Ok(())
        };
        // Whatever was ticked before goes, then what is ticked now comes back.
        unregister_assoc();
        if o.assoc_muse {
            progid("Muse.Playlist", "Плейлист Muse")?;
            let (e, _) = hk.create_subkey(r"Software\Classes\.muse").map_err(err)?;
            e.set_value("", &"Muse.Playlist").map_err(err)?;
            let (w, _) = hk.create_subkey(r"Software\Classes\.muse\OpenWithProgids").map_err(err)?;
            w.set_value("Muse.Playlist", &"").map_err(err)?;
            types.set_value(".muse", &"").map_err(err)?;
        }
        if o.assoc_audio {
            progid("Muse.Audio", "Звук для Muse")?;
            for ext in AUDIO {
                let (w, _) = hk.create_subkey(format!(r"Software\Classes\{ext}\OpenWithProgids")).map_err(err)?;
                w.set_value("Muse.Audio", &"").map_err(err)?;
                types.set_value(ext, &"").map_err(err)?;
            }
        }
        notify();
    }
    #[cfg(not(windows))]
    let _ = (o, m);
    Ok(())
}

#[cfg(windows)]
fn ymd(secs: u64) -> String {
    // Civil date from days since 1970 (Howard Hinnant's algorithm).
    let z = (secs / 86400) as i64 + 719468;
    let era = z.div_euclid(146097);
    let doe = z - era * 146097;
    let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let d = doy - (153 * mp + 2) / 5 + 1;
    let m = if mp < 10 { mp + 3 } else { mp - 9 };
    let y = yoe + era * 400 + if m <= 2 { 1 } else { 0 };
    format!("{y:04}{m:02}{d:02}")
}

#[cfg(windows)]
fn unregister_assoc() {
    use winreg::enums::{HKEY_CURRENT_USER, KEY_ALL_ACCESS};
    let hk = winreg::RegKey::predef(HKEY_CURRENT_USER);
    let _ = hk.delete_subkey_all(r"Software\Classes\Muse.Playlist");
    let _ = hk.delete_subkey_all(r"Software\Classes\Muse.Audio");
    if let Ok(k) = hk.open_subkey_with_flags(r"Software\Classes\.muse", KEY_ALL_ACCESS) {
        let v: String = k.get_value("").unwrap_or_default();
        if v == "Muse.Playlist" {
            let _ = k.delete_value("");
        }
    }
    for ext in std::iter::once(".muse").chain(AUDIO) {
        if let Ok(k) = hk.open_subkey_with_flags(format!(r"Software\Classes\{ext}\OpenWithProgids"), KEY_ALL_ACCESS) {
            let _ = k.delete_value("Muse.Playlist");
            let _ = k.delete_value("Muse.Audio");
        }
    }
    if let Ok(k) = hk.open_subkey_with_flags(r"Software\Classes\Applications\Muse.exe\SupportedTypes", KEY_ALL_ACCESS) {
        for ext in std::iter::once(".muse").chain(AUDIO) {
            let _ = k.delete_value(ext);
        }
    }
}

fn unregister() {
    #[cfg(windows)]
    {
        use winreg::enums::HKEY_CURRENT_USER;
        let hk = winreg::RegKey::predef(HKEY_CURRENT_USER);
        unregister_assoc();
        let _ = hk.delete_subkey_all(r"Software\Classes\Applications\Muse.exe");
        let _ = hk.delete_subkey_all(r"Software\Microsoft\Windows\CurrentVersion\App Paths\Muse.exe");
        let _ = hk.delete_subkey_all(KEY);
        notify();
    }
}

#[cfg(windows)]
fn notify() {
    use windows_sys::Win32::UI::Shell::{SHChangeNotify, SHCNE_ASSOCCHANGED, SHCNF_IDLIST};
    unsafe { SHChangeNotify(SHCNE_ASSOCCHANGED as i32, SHCNF_IDLIST, std::ptr::null(), std::ptr::null()) };
}
