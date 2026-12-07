//! Local OpenAI-compatible transport. Numeric loopback only, no DNS, proxies,
//! redirects, downloads or execution of model-supplied code. Cancellation closes
//! the owned socket. Worker threads keep network parsing off the Flutter thread.
use serde_json::{json, Value};
use std::{
    collections::{BTreeMap, VecDeque},
    io::{BufReader, Read, Write},
    net::{Shutdown, SocketAddr, TcpStream},
    sync::{
        atomic::{AtomicBool, AtomicU64, Ordering},
        Arc, Mutex, OnceLock,
    },
    thread,
    time::{Duration, Instant},
};
const MAX_LINE: usize = 1_048_576;
const MAX_BODY: usize = 4_000_000;
const MAX_QUEUE: usize = 4_000_000;
static INTERRUPTED_READS: AtomicU64 = AtomicU64::new(0);
#[derive(Clone)]
struct Endpoint {
    addr: SocketAddr,
    host: String,
    base: String,
}
impl Endpoint {
    fn parse(text: &str) -> Result<Self, String> {
        let rest = text
            .strip_prefix("http://")
            .ok_or("loopback_http_required")?;
        let (authority, path) = rest.split_once('/').unwrap_or((rest, ""));
        if !["", "v1", "v1/"].contains(&path) {
            return Err("invalid_api_path".into());
        }
        let addr: SocketAddr = authority
            .parse()
            .map_err(|_| "numeric_loopback_and_port_required")?;
        if !addr.ip().is_loopback() || addr.port() == 0 {
            return Err("loopback_http_required".into());
        }
        // SocketAddr parsing excludes credentials, DNS names, query strings and fragments.
        Ok(Self {
            addr,
            host: authority.into(),
            base: if path.is_empty() { "" } else { "/v1" }.into(),
        })
    }
    fn path(&self, suffix: &str) -> String {
        format!(
            "{}/{}",
            if self.base.is_empty() {
                "/v1"
            } else {
                &self.base
            },
            suffix
        )
    }
}
struct Control {
    cancelled: AtomicBool,
    socket: Mutex<Option<TcpStream>>,
}
impl Control {
    fn new() -> Self {
        Self {
            cancelled: AtomicBool::new(false),
            socket: Mutex::new(None),
        }
    }
    fn stop(&self) {
        self.cancelled.store(true, Ordering::SeqCst);
        if let Some(s) = self.socket.lock().unwrap().as_ref() {
            let _ = s.shutdown(Shutdown::Both);
        }
    }
    fn check(&self) -> Result<(), String> {
        if self.cancelled.load(Ordering::SeqCst) {
            Err("cancelled".into())
        } else {
            Ok(())
        }
    }
}
struct Body {
    reader: BufReader<TcpStream>,
    control: Arc<Control>,
    deadline: Instant,
    remaining: Option<usize>,
    chunked: bool,
    chunk_left: usize,
    chunk_end: bool,
    ended: bool,
}
impl Body {
    fn check(&self) -> Result<(), String> {
        self.control.check()?;
        if Instant::now() > self.deadline {
            return Err("provider_timeout".into());
        }
        Ok(())
    }
    fn raw(&mut self, buf: &mut [u8]) -> Result<usize, String> {
        loop {
            self.check()?;
            match self.reader.read(buf) {
                Ok(n) => return Ok(n),
                Err(e)
                    if matches!(
                        e.kind(),
                        std::io::ErrorKind::TimedOut
                            | std::io::ErrorKind::WouldBlock
                            | std::io::ErrorKind::Interrupted
                    ) =>
                {
                    if e.kind() == std::io::ErrorKind::Interrupted {
                        INTERRUPTED_READS.fetch_add(1, Ordering::Relaxed);
                    }
                    continue;
                }
                Err(e) => {
                    return Err(format!(
                        "provider_connection_closed: {:?} ({:?})",
                        e.kind(),
                        e.raw_os_error()
                    ))
                }
            }
        }
    }
    fn raw_line(&mut self, limit: usize) -> Result<String, String> {
        let mut v = Vec::new();
        loop {
            let mut c = [0];
            if self.raw(&mut c)? == 0 {
                return Err("truncated_http".into());
            }
            v.push(c[0]);
            if v.len() > limit {
                return Err("provider_line_limit".into());
            }
            if c[0] == b'\n' {
                return String::from_utf8(v).map_err(|_| "invalid_utf8".into());
            }
        }
    }
    fn byte(&mut self) -> Result<Option<u8>, String> {
        if self.ended {
            return Ok(None);
        }
        if self.chunked && self.chunk_left == 0 {
            if self.chunk_end && self.raw_line(2)? != "\r\n" {
                return Err("invalid_chunk_end".into());
            }
            let line = self.raw_line(128)?;
            let n = usize::from_str_radix(line.trim().split(';').next().unwrap_or(""), 16)
                .map_err(|_| "invalid_http_chunk")?;
            if n > 16_000_000 {
                return Err("provider_chunk_limit".into());
            }
            self.chunk_left = n;
            self.chunk_end = true;
            if n == 0 {
                // Consume bounded trailers so premature EOF is not reported as success.
                let mut size = 0;
                loop {
                    let line = self.raw_line(8192)?;
                    size += line.len();
                    if size > 65536 {
                        return Err("header_limit".into());
                    }
                    if line == "\r\n" {
                        break;
                    }
                }
                self.ended = true;
                return Ok(None);
            }
        }
        if !self.chunked && self.remaining == Some(0) {
            self.ended = true;
            return Ok(None);
        }
        let mut b = [0];
        if self.raw(&mut b)? == 0 {
            if self.chunked || self.remaining.is_some_and(|n| n != 0) {
                return Err("truncated_http".into());
            }
            self.ended = true;
            return Ok(None);
        }
        if self.chunked {
            self.chunk_left -= 1;
        }
        if let Some(n) = self.remaining.as_mut() {
            *n -= 1;
        }
        Ok(Some(b[0]))
    }
    fn line(&mut self) -> Result<Option<String>, String> {
        let mut v = Vec::new();
        while let Some(c) = self.byte()? {
            if c == b'\n' {
                return String::from_utf8(v)
                    .map(Some)
                    .map_err(|_| "invalid_utf8".into());
            }
            v.push(c);
            if v.len() > MAX_LINE {
                return Err("provider_line_limit".into());
            }
        }
        if v.is_empty() {
            Ok(None)
        } else {
            Err("truncated_sse".into())
        }
    }
    fn json(&mut self) -> Result<Value, String> {
        let mut data = Vec::new();
        while let Some(b) = self.byte()? {
            data.push(b);
            if data.len() > MAX_BODY {
                return Err("provider_body_limit".into());
            }
        }
        serde_json::from_slice(&data).map_err(|_| "invalid_provider_json".into())
    }
}
fn open(
    endpoint: &Endpoint,
    suffix: &str,
    body: Option<&Value>,
    key: &str,
    control: Arc<Control>,
    seconds: u64,
) -> Result<Body, String> {
    control.check()?;
    if key.len() > 4096 || key.bytes().any(|b| b < 32 || b == 127) {
        return Err("invalid_api_key".into());
    }
    let mut stream = TcpStream::connect_timeout(&endpoint.addr, Duration::from_secs(3))
        .map_err(|_| "provider_unreachable")?;
    stream
        .set_read_timeout(Some(Duration::from_millis(250)))
        .map_err(|_| "socket_error")?;
    stream
        .set_write_timeout(Some(Duration::from_secs(5)))
        .map_err(|_| "socket_error")?;
    *control.socket.lock().unwrap() = Some(stream.try_clone().map_err(|_| "socket_error")?);
    control.check()?;
    let payload = body.map(Value::to_string).unwrap_or_default();
    if payload.len() > MAX_BODY {
        return Err("provider_body_limit".into());
    }
    let request = format!("{} {} HTTP/1.1\r\nHost: {}\r\nConnection: close\r\nContent-Type: application/json\r\nAccept: {}\r\nContent-Length: {}\r\n{}\r\n{}", if body.is_some() {"POST"} else {"GET"}, endpoint.path(suffix), endpoint.host, if body.is_some(){"text/event-stream"}else{"application/json"},payload.len(),if key.is_empty(){String::new()}else{format!("Authorization: Bearer {key}\r\n")},payload);
    stream
        .write_all(request.as_bytes())
        .map_err(|_| "provider_send_failed")?;
    let mut reader = Body {
        reader: BufReader::new(stream),
        control,
        deadline: Instant::now() + Duration::from_secs(seconds),
        remaining: None,
        chunked: false,
        chunk_left: 0,
        chunk_end: false,
        ended: false,
    };
    let status = reader.raw_line(8192)?;
    let mut parts = status.split_whitespace();
    if !matches!(parts.next(), Some("HTTP/1.0" | "HTTP/1.1")) || parts.next() != Some("200") {
        return Err("provider_http_error".into());
    }
    let mut size = status.len();
    let mut length = None;
    let mut encoding = None;
    loop {
        let line = reader.raw_line(8192)?;
        size += line.len();
        if size > 65536 {
            return Err("header_limit".into());
        }
        if line == "\r\n" {
            break;
        }
        let (k, v) = line.split_once(':').ok_or("invalid_http_header")?;
        match k.to_ascii_lowercase().as_str() {
            "content-length" => {
                if length.is_some() {
                    return Err("duplicate_content_length".into());
                }
                length = Some(
                    v.trim()
                        .parse::<usize>()
                        .map_err(|_| "invalid_content_length")?,
                );
            }
            "transfer-encoding" => {
                if encoding.is_some() {
                    return Err("duplicate_transfer_encoding".into());
                }
                encoding = Some(v.trim().to_ascii_lowercase());
            }
            "content-encoding" if v.trim() != "identity" => {
                return Err("unsupported_content_encoding".into())
            }
            _ => {}
        }
    }
    if encoding.is_some() && (encoding.as_deref() != Some("chunked") || length.is_some()) {
        return Err("ambiguous_http_framing".into());
    }
    reader.chunked = encoding.is_some();
    reader.remaining = length;
    Ok(reader)
}
// Session-only secrets, scoped to provider + numeric endpoint. Never serialized
// into runtime.json and never exposed through diagnostics or the FFI response.
static KEYS: OnceLock<Mutex<BTreeMap<String, String>>> = OnceLock::new();
fn keys() -> &'static Mutex<BTreeMap<String, String>> {
    KEYS.get_or_init(|| Mutex::new(BTreeMap::new()))
}
fn identity(v: &Value, e: &Endpoint) -> String {
    format!("{}@{}", v["provider"].as_str().unwrap_or(""), e.addr)
}
fn profile(v: &Value) -> Result<(Endpoint, String), String> {
    if v["allowLocalHttp"] != true {
        return Err("local_http_permission_required".into());
    }
    if !matches!(
        v["provider"].as_str(),
        Some("exllamav2" | "exllamav3" | "mlx" | "vllm" | "openai_local")
    ) {
        return Err("unknown_provider".into());
    }
    let e = Endpoint::parse(v["address"].as_str().ok_or("invalid_address")?)?;
    let key = match v.get("apiKey") {
        Some(key) => key.as_str().ok_or("invalid_api_key")?.to_string(),
        None => keys()
            .lock()
            .unwrap()
            .get(&identity(v, &e))
            .cloned()
            .unwrap_or_default(),
    };
    Ok((e, key))
}
fn list(e: &Endpoint, key: &str, control: Arc<Control>) -> Result<Vec<String>, String> {
    let data = open(e, "models", None, key, control, 30)?.json()?;
    let entries = data["data"]
        .as_array()
        .filter(|m| m.len() <= 10000)
        .ok_or("invalid_model_list")?;
    let mut ids = Vec::new();
    for entry in entries {
        let id = entry["id"]
            .as_str()
            .filter(|s| !s.is_empty() && s.len() <= 4096)
            .ok_or("invalid_model_id")?;
        if !ids.iter().any(|i| i == id) {
            ids.push(id.to_string());
        }
    }
    Ok(ids)
}
pub fn models(v: &Value) -> Result<Value, String> {
    let (e, key) = profile(v)?;
    let ids = list(&e, &key, Arc::new(Control::new()))?;
    if v.get("apiKey").is_some() {
        let mut keys = keys().lock().unwrap();
        let id = identity(v, &e);
        if key.is_empty() {
            keys.remove(&id);
        } else {
            keys.insert(id, key);
        }
        while keys.len() > 16 {
            let first = keys.keys().next().unwrap().clone();
            keys.remove(&first);
        }
    }
    Ok(json!(ids))
}

struct State {
    queue: VecDeque<Value>,
    bytes: usize,
    done: bool,
}
struct Session {
    id: u64,
    control: Arc<Control>,
    state: Mutex<State>,
}
static ACTIVE: OnceLock<Mutex<Option<Arc<Session>>>> = OnceLock::new();
static NEXT: AtomicU64 = AtomicU64::new(1);
fn active() -> &'static Mutex<Option<Arc<Session>>> {
    ACTIVE.get_or_init(|| Mutex::new(None))
}
impl Session {
    fn push(&self, v: Value) -> Result<(), String> {
        self.control.check()?;
        let mut state = self.state.lock().unwrap();
        let size = v.to_string().len();
        if state.bytes + size > MAX_QUEUE || state.queue.len() >= 1024 {
            return Err("provider_queue_limit".into());
        }
        state.bytes += size;
        state.queue.push_back(v);
        Ok(())
    }
    fn finish(&self, error: Option<String>) {
        let mut state = self.state.lock().unwrap();
        if let Some(e) = error {
            state.queue.push_back(json!({"error":e}));
        }
        state.done = true;
        // Release the socket after the worker has left the read loop.
        self.control.socket.lock().unwrap().take();
    }
}
fn generate(v: &Value, e: &Endpoint, key: &str, s: &Session) -> Result<(), String> {
    let model = v["model"].as_str().ok_or("missing_model")?;
    if !list(e, key, s.control.clone())?.iter().any(|i| i == model) {
        return Err("model_not_served".into());
    }
    let messages = v["messages"]
        .as_array()
        .filter(|a| !a.is_empty() && a.len() <= 10000)
        .ok_or("invalid_messages")?;
    for m in messages {
        if !matches!(m["role"].as_str(), Some("system" | "user" | "assistant"))
            || !m["content"].is_string()
        {
            return Err("invalid_message".into());
        }
    }
    let max = v["maxTokens"]
        .as_u64()
        .filter(|n| (1..=131072).contains(n))
        .ok_or("invalid_max_tokens")?;
    let temperature = v["temperature"]
        .as_f64()
        .filter(|n| (0.0..=2.0).contains(n))
        .ok_or("invalid_temperature")?;
    let mut body = json!({"model":model,"messages":messages,"stream":true,"max_tokens":max,"temperature":temperature,"stream_options":{"include_usage":true}});
    // Schema forcing is provider-specific. Never assert that an untested provider enforces it.
    if v["provider"] == "vllm" && v["schema"].is_object() {
        body["response_format"] = json!({"type":"json_schema","json_schema":{"name":"zaskia_decision","strict":true,"schema":v["schema"]}});
    }
    if v["nativeSchema"].is_object() {
        body["response_format"] = json!({"type":"json_object","schema":v["nativeSchema"]});
    }
    let seconds = v["timeoutSeconds"].as_u64().unwrap_or(180).clamp(10, 600);
    let mut reader = open(
        e,
        "chat/completions",
        Some(&body),
        key,
        s.control.clone(),
        seconds,
    )?;
    let mut payload = String::new();
    let mut tokens = None;
    let mut duration = None;
    let mut ended = false;
    while let Some(line) = reader.line()? {
        let line = line.trim_end_matches('\r');
        if line.is_empty() {
            if payload.is_empty() {
                continue;
            }
            if payload.trim() == "[DONE]" {
                payload.clear();
                ended = true;
                break;
            }
            let data: Value = serde_json::from_str(&payload).map_err(|_| "invalid_sse_json")?;
            payload.clear();
            if data.get("error").is_some() {
                return Err("provider_generation_error".into());
            }
            if let Some(ms) = data["timings"]["predicted_ms"]
                .as_f64()
                .filter(|ms| ms.is_finite() && *ms >= 0.0)
            {
                duration = Some(ms * 1_000_000.0);
            }
            if let Some(n) = data["usage"]["completion_tokens"].as_u64() {
                tokens = Some(n);
            }
            if let Some(choices) = data["choices"].as_array() {
                for c in choices {
                    if c["index"].as_u64().unwrap_or(0) != 0 {
                        continue;
                    }
                    if let Some(text) = c["delta"]["content"].as_str().filter(|t| !t.is_empty()) {
                        s.push(json!({"message":{"content":text},"done":false}))?;
                    }
                    if c["finish_reason"].is_string() {
                        ended = true;
                    }
                }
            }
        } else if let Some(data) = line.strip_prefix("data:") {
            if !payload.is_empty() {
                payload.push('\n');
            }
            payload.push_str(data.strip_prefix(' ').unwrap_or(data));
            if payload.len() > MAX_LINE {
                return Err("provider_event_limit".into());
            }
        }
    }
    if !ended || !payload.is_empty() {
        return Err("truncated_generation".into());
    }
    s.control.check()?;
    let mut done = json!({"message":{"content":""},"done":true});
    if let Some(n) = tokens {
        done["eval_count"] = json!(n);
    }
    if let Some(ns) = duration {
        done["eval_duration"] = json!(ns);
    }
    s.push(done)
}
pub fn start(v: &Value) -> Result<Value, String> {
    let (endpoint, key) = profile(v)?;
    let mut slot = active().lock().unwrap();
    if slot.is_some() {
        return Err("provider_busy".into());
    }
    let s = Arc::new(Session {
        id: NEXT.fetch_add(1, Ordering::SeqCst),
        control: Arc::new(Control::new()),
        state: Mutex::new(State {
            queue: VecDeque::new(),
            bytes: 0,
            done: false,
        }),
    });
    *slot = Some(s.clone());
    let id = s.id;
    let request = v.clone();
    if thread::Builder::new()
        .name("zaskia-local-provider".into())
        .spawn(move || {
            let result = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
                generate(&request, &endpoint, &key, &s)
            }));
            s.finish(match result {
                Ok(Ok(())) => None,
                Ok(Err(e)) => Some(e),
                Err(_) => Some("provider_worker_failed".into()),
            });
        })
        .is_err()
    {
        *slot = None;
        return Err("provider_worker_failed".into());
    }
    Ok(json!({"session":id}))
}
fn session(v: &Value) -> Result<Arc<Session>, String> {
    let id = v["session"].as_u64().ok_or("invalid_session")?;
    active()
        .lock()
        .unwrap()
        .as_ref()
        .filter(|s| s.id == id)
        .cloned()
        .ok_or_else(|| "unknown_session".into())
}
pub fn poll(v: &Value) -> Result<Value, String> {
    let s = session(v)?;
    let mut state = s.state.lock().unwrap();
    let count = state.queue.len().min(64);
    let packets: Vec<_> = state.queue.drain(..count).collect();
    state.bytes = state.queue.iter().map(|v| v.to_string().len()).sum();
    let done = state.done && state.queue.is_empty();
    drop(state);
    if done {
        let mut slot = active().lock().unwrap();
        if slot.as_ref().is_some_and(|a| a.id == s.id) {
            *slot = None;
        }
    }
    Ok(json!({"packets":packets,"finished":done}))
}
pub fn cancel(v: &Value) -> Result<Value, String> {
    let s = session(v)?;
    s.control.stop();
    Ok(json!({"cancelled":true}))
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn rejects_nonlocal_endpoints_and_injection() {
        for s in [
            "http://example.com:8080",
            "http://127.0.0.1.evil:8080",
            "http://192.168.1.2:8000",
            "http://127.0.0.1:3/x",
            "http://u:p@127.0.0.1:3",
            "https://127.0.0.1:3",
            "http://127.0.0.1:3/?x=1",
        ] {
            assert!(Endpoint::parse(s).is_err(), "{s}");
        }
        for s in ["http://127.0.0.1:8080", "http://[::1]:8000/v1"] {
            assert!(Endpoint::parse(s).is_ok());
        }
    }
}

pub fn busy() -> bool {
    active().lock().unwrap().is_some()
}

pub fn diagnostics() -> Value {
    json!({"interruptedReads":INTERRUPTED_READS.load(Ordering::Relaxed)})
}
