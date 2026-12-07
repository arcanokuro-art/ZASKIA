//! Owns the bundled llama.cpp process on desktop. No shell evaluation.
//! Android keeps its existing JNI transport until that platform is migrated.
use crate::{process_job, providers};
use serde_json::{json, Value};
use std::{
    fs::File,
    io::Read,
    net::TcpListener,
    path::Path,
    process::{Child, Command, Stdio},
    sync::{
        atomic::{AtomicBool, AtomicU64, Ordering},
        Arc, Mutex, OnceLock,
    },
    thread,
    time::{Duration, Instant},
};
struct Engine {
    child: Arc<Mutex<Child>>,
    _job: process_job::Job,
    path: String,
    executable: String,
    threads: u64,
    context: u64,
    address: String,
    key: String,
    log: Arc<Mutex<String>>,
    cancelled: AtomicBool,
    loaded: AtomicBool,
    session: AtomicU64,
}
static ENGINE: OnceLock<Mutex<Option<Arc<Engine>>>> = OnceLock::new();
fn slot() -> &'static Mutex<Option<Arc<Engine>>> {
    ENGINE.get_or_init(|| Mutex::new(None))
}
fn current() -> Result<Arc<Engine>, String> {
    slot()
        .lock()
        .unwrap()
        .as_ref()
        .cloned()
        .ok_or_else(|| "native_not_loaded".into())
}
impl Engine {
    fn stop(&self) {
        self.cancelled.store(true, Ordering::SeqCst);
        let id = self.session.load(Ordering::SeqCst);
        if id != 0 {
            let _ = providers::cancel(&json!({"session":id}));
        }
        if !self.loaded.load(Ordering::SeqCst) {
            #[cfg(target_os = "macos")]
            self.child.lock().unwrap().stdin.take();
            #[cfg(not(target_os = "macos"))]
            let _ = self.child.lock().unwrap().kill();
        }
    }
    fn terminate(&self) {
        self.stop();
        self.loaded.store(false, Ordering::SeqCst);
        #[cfg(target_os = "macos")]
        {
            // Closing the private pipe lets the wrapper terminate AND reap its
            // child. Killing only the wrapper would orphan the actual engine.
            self.child.lock().unwrap().stdin.take();
            let deadline = Instant::now() + Duration::from_secs(5);
            while self.alive() && Instant::now() < deadline {
                thread::sleep(Duration::from_millis(50));
            }
        }
        let mut child = self.child.lock().unwrap();
        let _ = child.kill();
        let _ = child.wait();
    }
    fn alive(&self) -> bool {
        matches!(self.child.lock().unwrap().try_wait(), Ok(None))
    }
    fn profile(&self) -> Value {
        json!({"provider":"openai_local","address":self.address,"apiKey":self.key,"allowLocalHttp":true})
    }
    fn status(&self) -> Value {
        let loaded = self.loaded.load(Ordering::SeqCst) && self.alive();
        let backend = if cfg!(target_os = "linux") {
            let pid = self.child.lock().unwrap().id();
            std::fs::read_to_string(format!("/proc/{pid}/maps"))
                .ok()
                .and_then(|maps| {
                    maps.split_whitespace().find_map(|s| {
                        s.rsplit('/')
                            .next()
                            .filter(|s| s.starts_with("libggml-cpu") && s.ends_with(".so"))
                            .map(String::from)
                    })
                })
        } else {
            None
        };
        json!({"pid":self.child.lock().unwrap().id(),"loaded":loaded,"path":if loaded {Some(&self.path)} else {None},"threads":self.threads,"context":self.context,"cpuBackend":backend,"busy":providers::busy(),"diagnostic":self.log.lock().unwrap().replace(&self.key,"[redacted]")})
    }
}
fn capture(mut input: impl Read + Send + 'static, log: Arc<Mutex<String>>) {
    thread::spawn(move || {
        let mut buffer = [0; 1024];
        while let Ok(n) = input.read(&mut buffer) {
            if n == 0 {
                break;
            }
            let mut s = log.lock().unwrap();
            s.push_str(&String::from_utf8_lossy(&buffer[..n]));
            if s.len() > 4000 {
                let mut cut = s.len() - 4000;
                while !s.is_char_boundary(cut) {
                    cut += 1;
                }
                s.drain(..cut);
            }
        }
    });
}
pub fn load(v: &Value) -> Result<Value, String> {
    if !cfg!(any(
        target_os = "linux",
        target_os = "windows",
        target_os = "macos"
    )) {
        return Err("native_desktop_only".into());
    }
    let path = v["path"].as_str().ok_or("missing_model_path")?;
    let exe = v["executable"].as_str().ok_or("missing_executable")?;
    let threads = v["threads"]
        .as_u64()
        .filter(|n| (1..=256).contains(n))
        .ok_or("invalid_threads")?;
    let context = v["context"]
        .as_u64()
        .filter(|n| (128..=1_048_576).contains(n))
        .ok_or("invalid_context")?;
    let mut header = [0; 4];
    File::open(path)
        .map_err(|_| "model_unreadable")?
        .read_exact(&mut header)
        .map_err(|_| "invalid_gguf")?;
    if &header != b"GGUF" {
        return Err("invalid_gguf".into());
    }
    if !Path::new(exe).is_file() {
        return Err("native_executable_missing".into());
    }
    {
        let mut state = slot().lock().unwrap();
        if let Some(previous) = state.as_ref() {
            if providers::busy() {
                return Err("provider_busy".into());
            }
            if !previous.loaded.load(Ordering::SeqCst) && previous.alive() {
                return Err("native_loading".into());
            }
            if previous.path == path
                && previous.executable == exe
                && previous.threads == threads
                && previous.context == context
                && previous.loaded.load(Ordering::SeqCst)
                && previous.alive()
            {
                return Ok(previous.status());
            }
            previous.terminate();
        }
        state.take();
    }
    let socket = TcpListener::bind("127.0.0.1:0").map_err(|_| "loopback_port_unavailable")?;
    let port = socket
        .local_addr()
        .map_err(|_| "loopback_port_unavailable")?
        .port();
    drop(socket);
    let mut random = [0; 32];
    getrandom::getrandom(&mut random).map_err(|_| "secure_random_unavailable")?;
    let mut key = String::with_capacity(64);
    const HEX: &[u8; 16] = b"0123456789abcdef";
    for byte in random {
        key.push(HEX[(byte >> 4) as usize] as char);
        key.push(HEX[(byte & 15) as usize] as char);
    }
    let cpu = thread::available_parallelism()
        .map(|n| n.get() as u64)
        .unwrap_or(threads)
        .max(1);
    let mut command = Command::new(exe);
    command
        .args([
            "--model",
            path,
            "--alias",
            "zaskia-local",
            "--host",
            "127.0.0.1",
            "--port",
            &port.to_string(),
            "--ctx-size",
            &context.to_string(),
            "--parallel",
            "1",
            // Extra idle-prompt RAM cache defaults to 8 GiB upstream. Keep the
            // active slot's normal KV reuse but avoid that additional cache on
            // small machines. Verified against the pinned server's CLI.
            "--cache-ram",
            "0",
            "--n-gpu-layers",
            "0",
            "--threads",
            &threads.min(cpu).to_string(),
            "--no-webui",
        ])
        .env("LLAMA_API_KEY", &key)
        .current_dir(Path::new(exe).parent().unwrap_or(Path::new(".")))
        .stdout(Stdio::piped())
        .stderr(Stdio::piped());
    // A private parent pipe is the macOS lifecycle capability, not user input.
    #[cfg(target_os = "macos")]
    command.stdin(Stdio::piped());
    #[cfg(target_os = "windows")]
    {
        use std::os::windows::process::CommandExt;
        command.creation_flags(0x08000000);
    }
    // Linux PDEATHSIG is tied to the spawning OS thread. A dedicated parent
    // thread must outlive the temporary Dart isolate that calls this FFI entry.
    let (sender, receiver) = std::sync::mpsc::sync_channel(1);
    let job = process_job::create()?;
    thread::Builder::new()
        .name("zaskia-engine-parent".into())
        .spawn(move || match command.spawn() {
            Ok(mut child) => {
                if let Err(e) = process_job::attach(&job, &child) {
                    let _ = child.kill();
                    let _ = child.wait();
                    let _ = sender.send(Err(e));
                    return;
                }
                let child = Arc::new(Mutex::new(child));
                if sender.send(Ok((child.clone(), job))).is_err() {
                    let mut c = child.lock().unwrap();
                    let _ = c.kill();
                    let _ = c.wait();
                    return;
                }
                loop {
                    if !matches!(child.lock().unwrap().try_wait(), Ok(None)) {
                        break;
                    }
                    thread::sleep(Duration::from_millis(200));
                }
            }
            Err(_) => {
                let _ = sender.send(Err("native_start_failed".to_string()));
            }
        })
        .map_err(|_| "native_parent_thread_failed")?;
    let (child, job) = receiver.recv().map_err(|_| "native_start_failed")??;
    let log = Arc::new(Mutex::new(String::new()));
    if let Some(out) = child.lock().unwrap().stdout.take() {
        capture(out, log.clone());
    }
    if let Some(err) = child.lock().unwrap().stderr.take() {
        capture(err, log.clone());
    }
    let engine = Arc::new(Engine {
        child,
        _job: job,
        path: path.into(),
        executable: exe.into(),
        threads,
        context,
        address: format!("http://127.0.0.1:{port}/v1"),
        key,
        log,
        cancelled: AtomicBool::new(false),
        loaded: AtomicBool::new(false),
        session: AtomicU64::new(0),
    });
    {
        let mut state = slot().lock().unwrap();
        // A concurrent load cannot replace a process another caller is starting.
        if state.is_some() {
            engine.terminate();
            return Err("native_loading".into());
        }
        *state = Some(engine.clone());
    }
    let deadline = Instant::now() + Duration::from_secs(300);
    let result = (|| {
        while Instant::now() < deadline {
            if engine.cancelled.load(Ordering::SeqCst) {
                return Err("cancelled".into());
            }
            if !engine.alive() {
                return Err("native_load_failed".into());
            }
            if providers::models(&engine.profile()).is_ok() {
                if engine.cancelled.load(Ordering::SeqCst) {
                    return Err("cancelled".into());
                }
                engine.loaded.store(true, Ordering::SeqCst);
                return Ok(engine.status());
            }
            thread::sleep(Duration::from_millis(200));
        }
        Err("native_load_timeout".into())
    })();
    if result.is_err() {
        engine.terminate();
        let mut state = slot().lock().unwrap();
        if state.as_ref().is_some_and(|e| Arc::ptr_eq(e, &engine)) {
            state.take();
        }
    }
    result
}
pub fn status() -> Value {
    current().map(|e| e.status()).unwrap_or_else(
        |_| json!({"loaded":false,"path":null,"cpuBackend":null,"busy":providers::busy()}),
    )
}
pub fn unload() -> Result<Value, String> {
    if providers::busy() {
        return Err("provider_busy".into());
    }
    if let Some(engine) = slot().lock().unwrap().take() {
        engine.terminate();
    }
    Ok(json!({"loaded":false}))
}
pub fn start(v: &Value) -> Result<Value, String> {
    let e = current()?;
    if !e.loaded.load(Ordering::SeqCst) || !e.alive() {
        return Err("native_not_loaded".into());
    }
    let mut request = v.clone();
    request["provider"] = json!("openai_local");
    request["address"] = json!(e.address);
    request["apiKey"] = json!(e.key);
    request["allowLocalHttp"] = json!(true);
    request["model"] = json!("zaskia-local");
    // llama.cpp's existing JSON schema dialect is maintained for native agent decisions.
    request["nativeSchema"] = v["schema"].clone();
    let result = providers::start(&request)?;
    e.session
        .store(result["session"].as_u64().unwrap(), Ordering::SeqCst);
    Ok(result)
}
pub fn stop() -> Result<Value, String> {
    if let Ok(e) = current() {
        e.stop();
    }
    Ok(json!({"cancelled":true}))
}

pub fn is_loaded() -> bool {
    current().is_ok_and(|e| e.loaded.load(Ordering::SeqCst) && e.alive())
}
