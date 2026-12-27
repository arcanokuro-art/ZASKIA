//! User-configured Ollama HTTP(S), JSON/NDJSON and cancellation. No tool authority.
use reqwest::{Client, Method, Url};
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
const MAX_BODY: usize = 4_000_000;
const MAX_LINE: usize = 1_048_576;
const MAX_QUEUE: usize = 4_000_000;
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
            Err("ollama-cancelled".into())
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
            return Err("ollama-output-limit".into());
        }
        loop {
            self.check()?;
            {
                let mut state = self.state.lock().map_err(|_| "ollama-state")?;
                if state.bytes + size <= MAX_QUEUE && state.queue.len() < 256 {
                    state.bytes += size;
                    state.queue.push_back(packet);
                    return Ok(());
                }
            }
            tokio::select! {biased;_ = self.cancelled()=>return Err("ollama-cancelled".into()),_ = self.room.notified()=>{}}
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
    method: Method,
    body: Option<String>,
    stream: bool,
    require_done: bool,
    timeout: Duration,
}
fn validate(request: &Value) -> Result<Input, String> {
    let url = Url::parse(request["url"].as_str().ok_or("ollama-url")?).map_err(|_| "ollama-url")?;
    // Existing Ollama settings allow user-selected LAN/Internet endpoints as well
    // as loopback. Unlike local-provider transport, DNS and verified HTTPS apply.
    if !matches!(url.scheme(), "http" | "https")
        || url.host_str().is_none()
        || !url.username().is_empty()
        || url.password().is_some()
        || url.fragment().is_some()
        || url.as_str().len() > 16384
    {
        return Err("ollama-url".into());
    }
    let method = match request["method"].as_str() {
        Some("GET") => Method::GET,
        Some("POST") => Method::POST,
        Some("DELETE") => Method::DELETE,
        _ => return Err("ollama-method".into()),
    };
    let body = match request.get("body") {
        None | Some(Value::Null) => None,
        Some(body) if body.is_object() => Some(body.to_string()),
        _ => return Err("ollama-body".into()),
    };
    if body.as_ref().is_some_and(|body| body.len() > MAX_BODY) {
        return Err("ollama-body-limit".into());
    }
    let seconds = request["timeoutSeconds"]
        .as_u64()
        .filter(|n| (1..=86400).contains(n))
        .ok_or("ollama-timeout")?;
    Ok(Input {
        url,
        method,
        body,
        stream: request["stream"] == true,
        require_done: request["requireDone"] == true,
        timeout: Duration::from_secs(seconds),
    })
}
fn packet(line: &[u8]) -> Result<Option<Value>, String> {
    if line.iter().all(u8::is_ascii_whitespace) {
        return Ok(None);
    }
    let value: Value = serde_json::from_slice(line).map_err(|_| "ollama-json")?;
    if !value.is_object() {
        return Err("ollama-json".into());
    }
    if value.get("error").is_some_and(|v| !v.is_null()) {
        return Err("ollama-backend-error".into());
    }
    Ok(Some(value))
}
async fn run(job: &Job, input: Input) -> Result<(), String> {
    job.check()?;
    let client = Client::builder()
        .no_proxy()
        .referer(false)
        .no_gzip()
        .no_brotli()
        .no_deflate()
        .no_zstd()
        .redirect(reqwest::redirect::Policy::none())
        .connect_timeout(Duration::from_secs(10))
        .pool_max_idle_per_host(0)
        .build()
        .map_err(|_| "ollama-client")?;
    let mut request = client
        .request(input.method, input.url)
        .header("Content-Type", "application/json")
        .header("Accept-Encoding", "identity");
    if let Some(body) = input.body {
        request = request.body(body);
    }
    let mut response = tokio::select! {biased;_ = job.cancelled()=>return Err("ollama-cancelled".into()),
    result=tokio::time::timeout(input.timeout,request.send())=>result.map_err(|_|"ollama-timeout")?.map_err(|_|"ollama-network")?};
    if !response.status().is_success() {
        return Err(format!("ollama-http-{}", response.status().as_u16()));
    }
    if response
        .headers()
        .get("content-encoding")
        .is_some_and(|v| v != "identity")
    {
        return Err("ollama-encoding".into());
    }
    let mut buffer = Vec::new();
    let mut done = false;
    loop {
        let chunk = tokio::select! {biased;_ = job.cancelled()=>return Err("ollama-cancelled".into()),
        result=tokio::time::timeout(input.timeout,response.chunk())=>result.map_err(|_|"ollama-timeout")?.map_err(|_|"ollama-network")?};
        let Some(chunk) = chunk else {
            break;
        };
        if !input.stream {
            if buffer.len() + chunk.len() > MAX_BODY {
                return Err("ollama-output-limit".into());
            }
            buffer.extend_from_slice(&chunk);
            continue;
        }
        // Consume byte slices before appending: a large HTTP chunk must not evade
        // the per-line bound, nor force the entire chunk into an owned buffer.
        for part in chunk.split_inclusive(|byte| *byte == b'\n') {
            if buffer.len() + part.len() > MAX_LINE {
                return Err("ollama-output-limit".into());
            }
            buffer.extend_from_slice(part);
            if part.last() == Some(&b'\n') {
                if let Some(value) = packet(&buffer)? {
                    done |= value["done"] == true;
                    job.push(value).await?;
                }
                buffer.clear();
            }
        }
    }
    if !input.stream {
        let value = if buffer.is_empty() {
            json!({})
        } else {
            packet(&buffer)?.ok_or("ollama-json")?
        };
        job.push(value).await?;
    } else {
        if let Some(value) = packet(&buffer)? {
            done |= value["done"] == true;
            job.push(value).await?;
        }
        if input.require_done && !done {
            return Err("ollama-interrupted".into());
        }
    }
    job.check()?;
    Ok(())
}
pub fn dispatch(request: &Value) -> Result<Value, String> {
    match request["op"].as_str() {
        Some("ollama.start") => {
            let input = validate(request)?;
            let runtime = crate::download_transport::runtime()?;
            let mut random = [0u8; 16];
            getrandom::getrandom(&mut random).map_err(|_| "ollama-random")?;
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
            let mut registry = jobs().lock().map_err(|_| "ollama-state")?;
            if registry.len() >= 16 {
                return Err("ollama-busy".into());
            }
            if registry.contains_key(&id) {
                return Err("ollama-random".into());
            }
            registry.insert(id.clone(), job.clone());
            drop(registry);
            let result = std::thread::Builder::new()
                .name("zaskia-ollama".into())
                .spawn(move || {
                    let result = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
                        runtime.block_on(async {
                            let timeout = input.timeout;
                            tokio::time::timeout(timeout, run(&job, input))
                                .await
                                .map_err(|_| "ollama-timeout".to_string())?
                        })
                    }))
                    .unwrap_or_else(|_| Err("ollama-worker".into()));
                    job.finish(result);
                });
            if result.is_err() {
                jobs().lock().map_err(|_| "ollama-state")?.remove(&id);
                return Err("ollama-worker".into());
            }
            Ok(json!({"id":id}))
        }
        Some(op @ ("ollama.poll" | "ollama.cancel" | "ollama.release")) => {
            let id = request["id"].as_str().ok_or("ollama-missing")?;
            let mut registry = jobs().lock().map_err(|_| "ollama-state")?;
            let job = registry.get(id).ok_or("ollama-missing")?.clone();
            if op == "ollama.cancel" {
                job.cancelled.store(true, Ordering::Release);
                job.wake.notify_one();
                return Ok(Value::Null);
            }
            let mut state = job.state.lock().map_err(|_| "ollama-state")?;
            if op == "ollama.release" {
                if !state.done {
                    return Err("ollama-busy".into());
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

/// Runtime choices are private app data, never tool permissions or executable code.
pub fn settings(request: &Value) -> Result<Value, String> {
    fn normalize(value: &Value) -> Result<Value, String> {
        let object = value.as_object().ok_or("runtime-settings-invalid")?;
        let mut result = json!({"address":"","model":"","useLocal":false,"localPath":"","providerKind":"ollama"});
        for key in ["address", "model", "localPath", "providerKind"] {
            if let Some(value) = object.get(key).filter(|v| !v.is_null()) {
                let text = value
                    .as_str()
                    .filter(|s| s.len() <= 16384)
                    .ok_or("runtime-settings-invalid")?;
                result[key] = json!(text);
            }
        }
        if let Some(value) = object.get("useLocal").filter(|v| !v.is_null()) {
            result["useLocal"] = json!(value.as_bool().ok_or("runtime-settings-invalid")?);
        }
        if ![
            "ollama",
            "exllamav2",
            "exllamav3",
            "mlx",
            "vllm",
            "openai_local",
        ]
        .contains(&result["providerKind"].as_str().unwrap_or(""))
        {
            result["providerKind"] = json!("ollama");
        }
        Ok(result)
    }
    let path = std::path::Path::new(request["path"].as_str().ok_or("runtime-settings-path")?);
    match request["op"].as_str() {
        Some("runtime.read") => crate::persistence::read(path)?
            .as_ref()
            .map(normalize)
            .transpose()
            .map(|v| v.unwrap_or(Value::Null)),
        Some("runtime.save") => crate::persistence::write(path, &normalize(&request["settings"])?),
        _ => Err("unknown_operation".into()),
    }
}
