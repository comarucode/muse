//! One HTTP client for the whole app: system certificates, the system proxy,
//! the same browser User-Agent the phone uses for public web APIs.

use std::io::Read;
use std::sync::OnceLock;
use std::time::Duration;

use serde_json::Value;
use ureq::tls::{RootCerts, TlsConfig, TlsProvider};

pub const UA: &str = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 \
(KHTML, like Gecko) Chrome/141.0.0.0 Safari/537.36";

pub type Res<T> = Result<T, String>;

fn build(per_read: Duration) -> ureq::Agent {
    let _ = rustls::crypto::ring::default_provider().install_default();
    ureq::Agent::config_builder()
        .tls_config(
            TlsConfig::builder()
                .provider(TlsProvider::Rustls)
                .root_certs(RootCerts::PlatformVerifier)
                .build(),
        )
        .http_status_as_error(false)
        .timeout_connect(Some(Duration::from_secs(10)))
        .timeout_recv_response(Some(Duration::from_secs(20)))
        .timeout_per_read(Some(per_read))
        .user_agent(UA)
        .max_redirects(8)
        .build()
        .into()
}

/// For API calls: short answers.
pub fn agent() -> &'static ureq::Agent {
    static A: OnceLock<ureq::Agent> = OnceLock::new();
    A.get_or_init(|| build(Duration::from_secs(20)))
}

/// For audio and pictures: long bodies.
pub fn media() -> &'static ureq::Agent {
    static A: OnceLock<ureq::Agent> = OnceLock::new();
    A.get_or_init(|| build(Duration::from_secs(30)))
}

fn text_of(mut res: ureq::http::Response<ureq::Body>, url: &str) -> Res<String> {
    let status = res.status().as_u16();
    let mut body = String::new();
    res.body_mut()
        .with_config()
        .limit(32 * 1024 * 1024)
        .reader()
        .read_to_string(&mut body)
        .map_err(|e| format!("{}: {e}", host(url)))?;
    if !(200..300).contains(&status) {
        return Err(format!("{} · HTTP {status}", host(url)));
    }
    Ok(body)
}

pub fn host(url: &str) -> String {
    url::Url::parse(url)
        .ok()
        .and_then(|u| u.host_str().map(str::to_string))
        .unwrap_or_else(|| "сеть".into())
}

pub fn get_text(url: &str, headers: &[(&str, &str)]) -> Res<String> {
    let mut req = agent().get(url).header("Accept", "application/json, */*");
    for (k, v) in headers {
        req = req.header(*k, *v);
    }
    let res = req.call().map_err(|e| explain(url, e))?;
    text_of(res, url)
}

/// GET with one more try when the connection drops: home Wi-Fi does that too.
pub fn get_json(url: &str, headers: &[(&str, &str)]) -> Res<Value> {
    let text = match get_text(url, headers) {
        Err(e) if !e.contains("HTTP") => get_text(url, headers)?,
        other => other?,
    };
    serde_json::from_str(&text).map_err(|e| format!("{}: не JSON ({e})", host(url)))
}

pub fn post_json(url: &str, body: &Value, headers: &[(&str, &str)]) -> Res<Value> {
    let mut req = agent().post(url).config().timeout_global(Some(Duration::from_secs(8))).build().header("Content-Type", "application/json");
    for (k, v) in headers {
        req = req.header(*k, *v);
    }
    let res = req
        .send(serde_json::to_vec(body).unwrap_or_default())
        .map_err(|e| explain(url, e))?;
    let text = text_of(res, url)?;
    serde_json::from_str(&text).map_err(|e| format!("{}: не JSON ({e})", host(url)))
}

pub fn get_bytes(url: &str, limit: u64) -> Res<Vec<u8>> {
    let mut res = media().get(url).call().map_err(|e| explain(url, e))?;
    let status = res.status().as_u16();
    if !(200..300).contains(&status) {
        return Err(format!("{} · HTTP {status}", host(url)));
    }
    let mut out = Vec::new();
    res.body_mut()
        .with_config()
        .limit(limit)
        .reader()
        .read_to_end(&mut out)
        .map_err(|e| format!("{}: {e}", host(url)))?;
    Ok(out)
}

pub fn explain(url: &str, e: ureq::Error) -> String {
    let h = host(url);
    match e {
        ureq::Error::Timeout(_) => format!("{h} не отвечает"),
        ureq::Error::HostNotFound => format!("{h}: нет сети или адрес не найден"),
        ureq::Error::ConnectionFailed => format!("{h}: не удалось подключиться"),
        ureq::Error::Io(io) => format!("{h}: {io}"),
        ureq::Error::Tls(t) => format!("{h}: защищённое соединение ({t})"),
        ureq::Error::Rustls(t) => format!("{h}: защищённое соединение ({t})"),
        other => format!("{h}: {other}"),
    }
}

pub fn enc(s: &str) -> String {
    url::form_urlencoded::byte_serialize(s.as_bytes()).collect()
}

/// Walks a JSON tree, calling [f] for every object.
pub fn walk<'a>(v: &'a Value, f: &mut dyn FnMut(&'a serde_json::Map<String, Value>)) {
    match v {
        Value::Object(m) => {
            f(m);
            for x in m.values() {
                walk(x, f);
            }
        }
        Value::Array(a) => {
            for x in a {
                walk(x, f);
            }
        }
        _ => {}
    }
}

pub fn s(v: &Value) -> String {
    match v {
        Value::String(s) => s.clone(),
        Value::Number(n) => n.to_string(),
        Value::Bool(b) => b.to_string(),
        _ => String::new(),
    }
}
