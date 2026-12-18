//! One Muse at a time: a second start (a .muse file opened from Explorer,
//! say) hands its files to the window already open and quits.

use std::io::{BufRead, BufReader, Write};
use std::net::{Ipv4Addr, TcpListener, TcpStream};
use std::time::Duration;

const PORT: u16 = 47613;
const HELLO: &str = "MUSE1";

pub enum Claim {
    /// This is the only Muse: it listens for the next ones.
    First(Option<TcpListener>),
    /// Another Muse took the files.
    Handed,
}

pub fn claim(files: &[String]) -> Claim {
    if std::env::var("MUSE_MANY").is_ok() {
        return Claim::First(None);
    }
    match TcpListener::bind((Ipv4Addr::LOCALHOST, PORT)) {
        Ok(l) => Claim::First(Some(l)),
        Err(_) => {
            // Someone holds the port: Muse, if it answers like one.
            let Ok(mut s) = TcpStream::connect_timeout(&(Ipv4Addr::LOCALHOST, PORT).into(), Duration::from_millis(800)) else {
                return Claim::First(None);
            };
            let _ = s.set_read_timeout(Some(Duration::from_secs(2)));
            let mut msg = format!("{HELLO}\n");
            for f in files {
                let p = std::path::Path::new(f);
                let full = std::fs::canonicalize(p).unwrap_or_else(|_| p.to_path_buf());
                msg.push_str(&full.to_string_lossy());
                msg.push('\n');
            }
            msg.push('\n');
            if s.write_all(msg.as_bytes()).is_err() {
                return Claim::First(None);
            }
            let mut answer = String::new();
            let _ = BufReader::new(&s).read_line(&mut answer);
            if answer.trim() == HELLO {
                Claim::Handed
            } else {
                Claim::First(None)
            }
        }
    }
}

/// Waits for later starts and passes their files on.
pub fn listen(l: TcpListener, mut got: impl FnMut(Vec<std::path::PathBuf>) + Send + 'static) {
    std::thread::Builder::new()
        .name("muse-single".into())
        .spawn(move || {
            for s in l.incoming().flatten() {
                let _ = s.set_read_timeout(Some(Duration::from_secs(2)));
                let mut r = BufReader::new(&s);
                let mut first = String::new();
                if r.read_line(&mut first).is_err() || first.trim() != HELLO {
                    continue;
                }
                let mut files = vec![];
                loop {
                    let mut line = String::new();
                    match r.read_line(&mut line) {
                        Ok(0) | Err(_) => break,
                        Ok(_) if line.trim().is_empty() => break,
                        Ok(_) => files.push(std::path::PathBuf::from(line.trim_end_matches(['\r', '\n']))),
                    }
                }
                let _ = (&s).write_all(format!("{HELLO}\n").as_bytes());
                got(files);
            }
        })
        .ok();
}
