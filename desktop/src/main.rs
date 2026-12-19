#![cfg_attr(all(windows, not(debug_assertions)), windows_subsystem = "windows")]

mod audio;
mod library;
mod model;
mod names;
mod net;
mod player;
mod single;
mod sources;
mod store;
mod ui;

fn main() {
    let args: Vec<String> = std::env::args().collect();
    if args.get(1).map(String::as_str) == Some("--version") {
        println!("Muse {}", env!("CARGO_PKG_VERSION"));
        return;
    }
    if args.len() > 2 && args[1] == "--link" {
        match sources::links::parse(&args[2]).ok_or("not a link".to_string()).and_then(|l| sources::links::open(&l)) {
            Ok(l) => {
                println!("{} · {} rows from {}", l.title, l.rows.len(), l.from);
                for r in l.rows.iter().take(3) {
                    println!("  {:?} -> {:?}", r, sources::links::find(r).map(|t| format!("{} — {} [{}]", t.artist, t.title, t.source())));
                }
            }
            Err(e) => println!("ERR {e}"),
        }
        return;
    }
    if args.len() > 2 && args[1] == "--ytaudio" {
        println!("{:?}", sources::yt::audio(&args[2]));
        return;
    }
    if args.len() > 2 && args[1] == "--search" {
        let src = match args.get(3).map(String::as_str) { Some("yt") => sources::Source::YouTube, Some("sc") => sources::Source::SoundCloud, _ => sources::Source::All };
        match sources::search(&args[2], src) {
            Ok(l) => for t in l.iter().take(8) { println!("{} — {} [{}] {} {:?} {}", t.artist, t.title, t.length(), t.source(), t.format, t.hls) },
            Err(e) => println!("ERR {e}"),
        }
        if args.get(4).map(String::as_str) == Some("play") {
            let l = sources::search(&args[2], src).unwrap();
            let t = l.iter().find(|t| !t.locked).unwrap();
            let p = sources::resolve(t);
            match p {
                Err(e) => println!("resolve ERR {e}"),
                Ok(p) => {
                    println!("resolved {} {:?} {:?}", p.provider, p.format, p.stand_in.as_ref().map(|t| t.title.clone()));
                    let (e, ev) = audio::engine::Engine::start(None);
                    e.load(1, p.input, 0.0); e.set_paused(false);
                    let t0 = std::time::Instant::now();
                    while t0.elapsed().as_secs() < 15 {
                        if let Ok(x) = ev.recv_timeout(std::time::Duration::from_millis(1000)) { println!("{:.1}s {x:?}", t0.elapsed().as_secs_f32()); if let audio::engine::Event::Ready{..} = x { e.seek(60.0); } }
                        println!("pos {:.1} starving {}", e.position(), e.buffering());
                    }
                }
            }
        }
        return;
    }
    if args.len() > 2 && args[1] == "--player" {
        // The whole player on the first YouTube result: what plays, from where.
        let l = sources::search(&args[2], sources::Source::YouTube).unwrap_or_default();
        let Some(t) = l.into_iter().find(|t| !t.locked) else { println!("nothing found"); return };
        println!("song: {} — {} [{}] {}", t.artist, t.title, t.length(), t.endpoint());
        println!("remembered: {:?}", sources::remembered(&t).map(|o| o.title));
        let mut p = player::Player::new(None);
        p.play_list(vec![t], 0);
        let t0 = std::time::Instant::now();
        let mut last = String::new();
        while t0.elapsed().as_secs() < 40 {
            p.tick();
            let now = format!("{:?} via {} {:?}", p.state, p.provider, p.format);
            if now != last {
                println!("{:5.1}s {now}", t0.elapsed().as_secs_f32());
                last = now;
            }
            if matches!(p.state, player::State::Playing) && p.position() > 3.0 {
                println!("{:5.1}s playing at {:.1}", t0.elapsed().as_secs_f32(), p.position());
                break;
            }
            if matches!(p.state, player::State::Failed(_)) {
                break;
            }
            std::thread::sleep(std::time::Duration::from_millis(50));
        }
        return;
    }
    if args.len() > 2 && args[1] == "--play" {
        let (e, ev) = audio::engine::Engine::start(None);
        let input = if args[2].starts_with("http") {
            audio::engine::Input::Url { url: args[2].clone(), headers: vec![], hls: args[2].contains(".m3u8") || args.get(3).map(|s| s == "hls").unwrap_or(false), hint: None }
        } else {
            audio::engine::Input::File(args[2].clone().into())
        };
        e.load(1, input, 0.0);
        e.set_paused(false);
        let t0 = std::time::Instant::now();
        loop {
            if let Ok(x) = ev.recv_timeout(std::time::Duration::from_millis(500)) {
                println!("{:.1}s event {x:?}", t0.elapsed().as_secs_f32());
                if matches!(x, audio::engine::Event::Ended { .. } | audio::engine::Event::Failed { .. }) { break; }
                if let audio::engine::Event::Ready { .. } = x { if std::env::var("SEEK").is_ok() { e.seek(20.0); } }
                println!("dev {:?} err {:?}", e.shared.device_name.lock().unwrap(), e.shared.device_error.lock().unwrap());
            }
            println!("pos {:.2} buf {}", e.position(), e.buffering());
            if t0.elapsed().as_secs() > 12 { break; }
        }
    }
    let files: Vec<String> = args.iter().skip(1).filter(|a| !a.starts_with("--")).cloned().collect();
    let listener = match single::claim(&files) {
        single::Claim::Handed => return,
        single::Claim::First(l) => l,
    };
    let icon = image::load_from_memory(include_bytes!("../assets/icon.png")).ok().map(|i| {
        let i = i.to_rgba8();
        egui::IconData { width: i.width(), height: i.height(), rgba: i.into_raw() }
    });
    let mut viewport = egui::ViewportBuilder::default()
        .with_title("Muse")
        .with_app_id("muse")
        .with_inner_size([1280.0, 820.0])
        .with_min_inner_size([980.0, 620.0])
        .with_drag_and_drop(true)
        // Muse draws its own frame and buttons.
        .with_decorations(false)
        .with_fullscreen(store::read_as::<ui::Settings>("settings").map(|s| s.fullscreen).unwrap_or(true));
    if let Some(i) = icon {
        viewport = viewport.with_icon(std::sync::Arc::new(i));
    }
    let options = eframe::NativeOptions { viewport, ..Default::default() };
    if let Err(e) = eframe::run_native("Muse", options, Box::new(move |cc| Ok(Box::new(ui::App::new(cc, listener))))) {
        eprintln!("muse: {e}");
    }
}
