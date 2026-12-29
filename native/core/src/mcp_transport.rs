//! Fixed-profile loopback MCP HTTP/SSE, bounded responses and owned cancellation.
use reqwest::{Client, Url};
use serde_json::{json, Value};
use std::{
    collections::{HashMap, VecDeque},
    sync::{
        atomic::{AtomicBool, Ordering},
        Arc, Mutex, OnceLock,
    },
    time::Duration,
};
use tokio::sync::Notify;
const MAX_QUEUE: usize = 131072;
static JOBS: OnceLock<Mutex<HashMap<String, Arc<Job>>>> = OnceLock::new();
fn jobs() -> &'static Mutex<HashMap<String, Arc<Job>>> {
    JOBS.get_or_init(Default::default)
}
struct State {
    queue: VecDeque<Value>,
    bytes: usize,
    done: bool,
    error: Option<String>,
}
struct Job {
    state: Mutex<State>,
    cancelled: AtomicBool,
    wake: Notify,
    room: Notify,
}
impl Job {
    fn check(&self) -> Result<(), String> {
        if self.cancelled.load(Ordering::Acquire) {
            Err("mcp-cancelled".into())
        } else {
            Ok(())
        }
    }
    async fn cancelled(&self) {
        while !self.cancelled.load(Ordering::Acquire) {
            self.wake.notified().await;
        }
    }
    async fn push(&self, packet: Value) -> Result<(), String> {
        let size = packet.to_string().len();
        if size > MAX_QUEUE {
            return Err("mcp-output-limit".into());
        }
        loop {
            self.check()?;
            {
                let mut state = self.state.lock().map_err(|_| "mcp-state")?;
                if state.bytes + size <= MAX_QUEUE && state.queue.len() < 256 {
                    state.bytes += size;
                    state.queue.push_back(packet);
                    return Ok(());
                }
            }
            tokio::select! {biased;_ = self.cancelled()=>return Err("mcp-cancelled".into()),_ = self.room.notified()=>{}}
        }
    }
    fn finish(&self, result: Result<(), String>) {
        let mut state = self.state.lock().unwrap_or_else(|e| e.into_inner());
        if let Err(error) = result {
            state.error = Some(error);
        }
        state.done = true;
    }
}
struct Input {
    url: Url,
    body: String,
    id: Value,
    notification: bool,
    session: Option<String>,
    timeout: Duration,
}
fn session(value: &str) -> Result<String, String> {
    if value.is_empty() || value.len() > 512 || !value.bytes().all(|b| (0x21..=0x7e).contains(&b)) {
        return Err("mcp-session".into());
    }
    Ok(value.into())
}
fn validate(v: &Value) -> Result<Input, String> {
    if v["allowNetwork"] != true {
        return Err("network-denied".into());
    }
    let endpoint =
        crate::mcp_protocol::dispatch(&json!({"op":"mcp.endpoint","address":v["address"]}))?;
    let url = Url::parse(endpoint.as_str().ok_or("mcp-loopback-only")?)
        .map_err(|_| "mcp-loopback-only")?;
    let method = v["method"].as_str().ok_or("mcp-method")?;
    let notification = v["notification"] == true;
    if ![
        "initialize",
        "notifications/initialized",
        "tools/list",
        "tools/call",
        "notifications/cancelled",
    ]
    .contains(&method)
    {
        return Err("mcp-method".into());
    }
    if notification != method.starts_with("notifications/") {
        return Err("mcp-method".into());
    }
    if !notification && v["requestId"].as_u64().filter(|n| *n > 0).is_none() {
        return Err("mcp-rpc".into());
    }
    if !v["params"].is_object() {
        return Err("mcp-rpc".into());
    }
    let mut body = json!({"jsonrpc":"2.0"});
    if !notification {
        body["id"] = v["requestId"].clone();
    }
    body["method"] = json!(method);
    body["params"] = v["params"].clone();
    let body = body.to_string();
    if body.len() > 65536 {
        return Err("mcp-request-limit".into());
    }
    let header = v["session"].as_str().map(session).transpose()?;
    Ok(Input {
        url,
        body,
        id: v["requestId"].clone(),
        notification,
        session: header,
        timeout: Duration::from_secs(45),
    })
}
fn frame(bytes: &[u8], id: &Value) -> Result<Option<Value>, String> {
    if bytes.iter().all(u8::is_ascii_whitespace) {
        return Ok(None);
    }
    let data: Value = serde_json::from_slice(bytes).map_err(|_| "mcp-rpc")?;
    if data["id"] != *id || !data["method"].is_null() {
        return Ok(None);
    }
    crate::mcp_protocol::dispatch(&json!({"op":"mcp.result","data":data,"id":id})).map(Some)
}
async fn run(job: &Job, input: Input) -> Result<(), String> {
    job.check()?;
    let client = Client::builder()
        .no_proxy()
        .redirect(reqwest::redirect::Policy::none())
        .connect_timeout(Duration::from_secs(5))
        .build()
        .map_err(|_| "mcp-client")?;
    let mut request = client
        .post(input.url)
        .header("Content-Type", "application/json")
        .header("Accept", "application/json, text/event-stream")
        .header("MCP-Protocol-Version", "2025-11-25")
        .body(input.body);
    if let Some(session) = input.session {
        request = request.header("Mcp-Session-Id", session);
    }
    let mut response = tokio::select! {biased;_ = job.cancelled()=>return Err("mcp-cancelled".into()),r=request.send()=>r.map_err(|_|"mcp-network")?};
    if !response.status().is_success() {
        return Err(format!("mcp-http-{}", response.status().as_u16()));
    }
    if response.headers().get_all("Mcp-Session-Id").iter().count() > 1 {
        return Err("mcp-session".into());
    }
    let header = response
        .headers()
        .get("Mcp-Session-Id")
        .map(|h| {
            h.to_str()
                .map_err(|_| "mcp-session")
                .and_then(|h| session(h).map_err(|_| "mcp-session"))
        })
        .transpose()?;
    if input.notification {
        if response.status().as_u16() != 202 {
            return Err("mcp-notification".into());
        }
        job.push(json!({"result":{},"session":header})).await?;
        return Ok(());
    }
    let sse = response
        .headers()
        .get("Content-Type")
        .and_then(|v| v.to_str().ok())
        .is_some_and(|v| {
            v.split(';')
                .next()
                .unwrap_or("")
                .trim()
                .eq_ignore_ascii_case("text/event-stream")
        });
    let mut total = 0usize;
    let mut pending = Vec::new();
    let mut event = Vec::new();
    loop {
        let chunk = tokio::select! {biased;_ = job.cancelled()=>return Err("mcp-cancelled".into()),r=response.chunk()=>r.map_err(|_|"mcp-network")?};
        let Some(chunk) = chunk else {
            break;
        };
        total += chunk.len();
        if total > 65536 {
            return Err("mcp-response-limit".into());
        }
        pending.extend_from_slice(&chunk);
        if sse {
            while let Some(end) = pending.iter().position(|b| *b == b'\n') {
                let raw: Vec<u8> = pending.drain(..=end).collect();
                let line = std::str::from_utf8(&raw)
                    .map_err(|_| "mcp-rpc")?
                    .trim_end_matches(['\r', '\n']);
                if let Some(data) = line.strip_prefix("data:") {
                    event.extend_from_slice(data.trim_start().as_bytes());
                    event.push(b'\n');
                }
                if line.is_empty() && !event.is_empty() {
                    if let Some(result) = frame(&event, &input.id)? {
                        job.push(json!({"result":result,"session":header})).await?;
                        return Ok(());
                    }
                    event.clear();
                }
            }
        }
    }
    let result = if sse {
        if let Some(data) = pending.strip_prefix(b"data:") {
            event.extend_from_slice(data);
        }
        frame(&event, &input.id)?.ok_or("mcp-incomplete")?
    } else {
        let data: Value = serde_json::from_slice(&pending).map_err(|_| "mcp-rpc")?;
        crate::mcp_protocol::dispatch(&json!({"op":"mcp.result","data":data,"id":input.id}))?
    };
    job.push(json!({"result":result,"session":header})).await?;
    Ok(())
}
pub fn dispatch(request: &Value) -> Result<Value, String> {
    match request["op"].as_str() {
        Some("mcpHttp.start") => {
            let input = validate(request)?;
            let runtime = crate::download_transport::runtime()?;
            let mut random = [0u8; 16];
            getrandom::getrandom(&mut random).map_err(|_| "mcp-random")?;
            let id = format!("{:032x}", u128::from_be_bytes(random));
            let job = Arc::new(Job {
                state: Mutex::new(State {
                    queue: VecDeque::new(),
                    bytes: 0,
                    done: false,
                    error: None,
                }),
                cancelled: AtomicBool::new(false),
                wake: Notify::new(),
                room: Notify::new(),
            });
            let mut registry = jobs().lock().map_err(|_| "mcp-state")?;
            if registry.len() >= 16 {
                return Err("mcp-busy".into());
            }
            if registry.contains_key(&id) {
                return Err("mcp-random".into());
            }
            registry.insert(id.clone(), job.clone());
            drop(registry);
            let result = std::thread::Builder::new()
                .name("zaskia-mcpHttp".into())
                .spawn(move || {
                    let result = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
                        runtime.block_on(async {
                            let timeout = input.timeout;
                            tokio::time::timeout(timeout, run(&job, input))
                                .await
                                .map_err(|_| "mcp-timeout".to_string())?
                        })
                    }))
                    .unwrap_or_else(|_| Err("mcp-worker".into()));
                    job.finish(result);
                });
            if result.is_err() {
                jobs().lock().map_err(|_| "mcp-state")?.remove(&id);
                return Err("mcp-worker".into());
            }
            Ok(json!({"id":id}))
        }
        Some(op @ ("mcpHttp.poll" | "mcpHttp.cancel" | "mcpHttp.release")) => {
            let id = request["id"].as_str().ok_or("mcp-missing")?;
            let mut registry = jobs().lock().map_err(|_| "mcp-state")?;
            let job = registry.get(id).ok_or("mcp-missing")?.clone();
            if op == "mcpHttp.cancel" {
                job.cancelled.store(true, Ordering::Release);
                job.wake.notify_one();
                return Ok(Value::Null);
            }
            let mut state = job.state.lock().map_err(|_| "mcp-state")?;
            if op == "mcpHttp.release" {
                if !state.done {
                    return Err("mcp-busy".into());
                }
                registry.remove(id);
                return Ok(Value::Null);
            }
            let packets: Vec<Value> = state.queue.drain(..).collect();
            state.bytes = 0;
            job.room.notify_one();
            Ok(json!({"packets":packets,"done":state.done,"error":state.error}))
        }
        _ => Err("unknown_operation".into()),
    }
}
