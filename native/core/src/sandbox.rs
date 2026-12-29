//! Linux bubblewrap execution. Never falls back to a host shell.
use serde_json::{json, Value};
use std::{
    collections::HashMap,
    sync::{
        atomic::{AtomicBool, Ordering},
        Arc, Mutex, OnceLock,
    },
};
struct State {
    done: bool,
    result: Value,
    error: Option<String>,
}
struct Job {
    cancelled: AtomicBool,
    state: Mutex<State>,
}
static JOBS: OnceLock<Mutex<HashMap<String, Arc<Job>>>> = OnceLock::new();
fn jobs() -> &'static Mutex<HashMap<String, Arc<Job>>> {
    JOBS.get_or_init(Default::default)
}
fn arguments(v: &Value) -> Result<Vec<String>, String> {
    let mut capability = v.clone();
    capability["op"] = json!("workspace.resolve");
    capability["path"] = json!("");
    let root = crate::workspace::dispatch(&capability)?;
    let root = root.as_str().ok_or("workspace-root")?;
    let command = v["program"]
        .as_str()
        .filter(|s| !s.contains('\0') && s.len() <= 256)
        .ok_or("sandbox-command")?;
    if !command.starts_with("/usr/bin/") && !command.starts_with("/bin/") {
        return Err("sandbox-command".into());
    }
    let args = v["arguments"]
        .as_array()
        .filter(|a| a.len() <= 40)
        .ok_or("sandbox-arguments")?;
    let mut result = vec![
        "--die-with-parent".into(),
        "--new-session".into(),
        "--unshare-all".into(),
    ];
    for root in ["/usr", "/bin", "/lib", "/lib64"] {
        if std::path::Path::new(root).is_dir() {
            result.extend(["--ro-bind".into(), root.into(), root.into()]);
        }
    }
    result.extend(
        [
            "--proc",
            "/proc",
            "--dev",
            "/dev",
            "--tmpfs",
            "/tmp",
            "--bind",
            root,
            "/work",
            "--chdir",
            "/work",
            "--clearenv",
            "--setenv",
            "PATH",
            "/usr/bin:/bin",
            "--setenv",
            "HOME",
            "/tmp",
            "--setenv",
            "LANG",
            "C.UTF-8",
            "--",
            command,
        ]
        .map(String::from),
    );
    for arg in args {
        result.push(
            arg.as_str()
                .filter(|s| {
                    s.len() <= 8192 && s.encode_utf16().count() <= 2048 && !s.contains('\0')
                })
                .ok_or("sandbox-arguments")?
                .into(),
        );
    }
    Ok(result)
}
#[cfg(target_os = "linux")]
fn run(job: &Job, v: &Value) -> Result<Value, String> {
    use std::os::unix::process::ExitStatusExt;
    use std::{
        io::Read,
        process::{Command, Stdio},
        sync::atomic::AtomicUsize,
        thread,
        time::{Duration, Instant},
    };
    let probe = v["probe"] == true;
    let executable = v["executable"]
        .as_str()
        .filter(|s| std::path::Path::new(s).is_absolute())
        .ok_or("sandbox-unavailable")?;
    if !std::path::Path::new(executable).is_file()
        || !std::path::Path::new("/usr/bin/prlimit").is_file()
    {
        return if probe {
            Ok(json!(false))
        } else {
            Err("sandbox-unavailable".into())
        };
    }
    if job.cancelled.load(Ordering::Acquire) {
        return if probe {
            Ok(json!(false))
        } else {
            Err("workspace-cancelled".into())
        };
    }
    let args = arguments(v)?;
    let mut command = if probe {
        Command::new(executable)
    } else {
        let mut c = Command::new("/usr/bin/prlimit");
        c.args([
            "--as=1073741824",
            "--nproc=64",
            "--fsize=33554432",
            "--cpu=30",
            "--",
            executable,
        ]);
        c
    };
    command
        .args(args)
        .env_clear()
        .env("PATH", "/usr/bin:/bin")
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped());
    let mut child = match command.spawn() {
        Ok(child) => child,
        Err(_) => {
            return if probe {
                Ok(json!(false))
            } else {
                Err("sandbox-start".into())
            }
        }
    };
    let count = Arc::new(AtomicUsize::new(0));
    let limited = Arc::new(AtomicBool::new(false));
    fn collect(mut input: impl Read, count: Arc<AtomicUsize>, limited: Arc<AtomicBool>) -> Vec<u8> {
        let mut result = Vec::new();
        let mut block = [0u8; 4096];
        loop {
            let n = match input.read(&mut block) {
                Ok(0) => break,
                Ok(n) => n,
                Err(e) if e.kind() == std::io::ErrorKind::Interrupted => continue,
                Err(_) => break,
            };
            let before = count.fetch_add(n, Ordering::AcqRel);
            let accepted = 32768usize.saturating_sub(before).min(n);
            result.extend_from_slice(&block[..accepted]);
            if accepted < n {
                limited.store(true, Ordering::Release);
                break;
            }
        }
        result
    }
    let stdout = child.stdout.take().ok_or("sandbox-stream")?;
    let stderr = child.stderr.take().ok_or("sandbox-stream")?;
    let out_count = count.clone();
    let out_limited = limited.clone();
    let out = thread::Builder::new()
        .name("zaskia-sandbox-out".into())
        .spawn(move || collect(stdout, out_count, out_limited));
    let err_count = count.clone();
    let err_limited = limited.clone();
    let err = thread::Builder::new()
        .name("zaskia-sandbox-err".into())
        .spawn(move || collect(stderr, err_count, err_limited));
    if out.is_err() || err.is_err() {
        let _ = child.kill();
        let _ = child.wait();
        if let Ok(handle) = out {
            let _ = handle.join();
        }
        if let Ok(handle) = err {
            let _ = handle.join();
        }
        return Err("sandbox-worker".into());
    }
    let deadline = Instant::now() + Duration::from_secs(if probe { 5 } else { 60 });
    let status = loop {
        if job.cancelled.load(Ordering::Acquire)
            || limited.load(Ordering::Acquire)
            || Instant::now() >= deadline
        {
            if Instant::now() >= deadline {
                limited.store(true, Ordering::Release);
            }
            let _ = child.kill();
            break child.wait().map_err(|_| "sandbox-wait");
        }
        match child.try_wait() {
            Ok(Some(status)) => break Ok(status),
            Ok(None) => thread::sleep(Duration::from_millis(10)),
            Err(_) => {
                let _ = child.kill();
                let _ = child.wait();
                break Err("sandbox-wait");
            }
        }
    };
    let output = out
        .map_err(|_| "sandbox-worker")?
        .join()
        .map_err(|_| "sandbox-worker")?;
    let errors = err
        .map_err(|_| "sandbox-worker")?
        .join()
        .map_err(|_| "sandbox-worker")?;
    let status = status?;
    if probe {
        return Ok(json!(
            !job.cancelled.load(Ordering::Acquire)
                && !limited.load(Ordering::Acquire)
                && status.success()
        ));
    }
    if job.cancelled.load(Ordering::Acquire) {
        return Err("workspace-cancelled".into());
    }
    Ok(
        json!({"exitCode":status.code().unwrap_or_else(||-status.signal().unwrap_or(1)),"stdout":String::from_utf8_lossy(&output),"stderr":String::from_utf8_lossy(&errors),"limited":limited.load(Ordering::Acquire),"sandbox":"bubblewrap","network":false,"cwd":"/work"}),
    )
}
#[cfg(not(target_os = "linux"))]
fn run(_job: &Job, v: &Value) -> Result<Value, String> {
    if v["probe"] == true {
        Ok(json!(false))
    } else {
        Err("sandbox-unavailable".into())
    }
}
pub fn dispatch(v: &Value) -> Result<Value, String> {
    match v["op"].as_str() {
        Some("sandbox.arguments") => Ok(json!(arguments(v)?)),
        Some("sandbox.start") => {
            let probe = v["probe"] == true;
            if !probe && v["approved"] != true {
                return Err("sandbox-approval".into());
            }
            let mut input = v.clone();
            if probe {
                input["program"] = json!("/usr/bin/true");
                input["arguments"] = json!([]);
            }
            // Validate the selected workspace before creating a worker.
            arguments(&input)?;
            let mut bytes = [0u8; 16];
            getrandom::getrandom(&mut bytes).map_err(|_| "sandbox-random")?;
            let id = format!("{:032x}", u128::from_be_bytes(bytes));
            let job = Arc::new(Job {
                cancelled: AtomicBool::new(false),
                state: Mutex::new(State {
                    done: false,
                    result: Value::Null,
                    error: None,
                }),
            });
            let mut registry = jobs().lock().map_err(|_| "sandbox-state")?;
            if registry.len() >= 4 {
                return Err("sandbox-busy".into());
            }
            if registry.contains_key(&id) {
                return Err("sandbox-random".into());
            }
            registry.insert(id.clone(), job.clone());
            drop(registry);
            if std::thread::Builder::new()
                .name("zaskia-sandbox".into())
                .spawn(move || {
                    let result = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
                        run(&job, &input)
                    }))
                    .unwrap_or_else(|_| Err("sandbox-worker".into()));
                    let mut state = job.state.lock().unwrap_or_else(|e| e.into_inner());
                    match result {
                        Ok(value) => state.result = value,
                        Err(error) => state.error = Some(error),
                    }
                    state.done = true;
                })
                .is_err()
            {
                jobs().lock().map_err(|_| "sandbox-state")?.remove(&id);
                return Err("sandbox-worker".into());
            }
            Ok(json!({"id":id}))
        }
        Some(op @ ("sandbox.poll" | "sandbox.cancel" | "sandbox.release")) => {
            let id = v["id"].as_str().ok_or("sandbox-state")?;
            let mut registry = jobs().lock().map_err(|_| "sandbox-state")?;
            let job = registry.get(id).ok_or("sandbox-state")?.clone();
            if op == "sandbox.cancel" {
                job.cancelled.store(true, Ordering::Release);
                return Ok(Value::Null);
            }
            let state = job.state.lock().map_err(|_| "sandbox-state")?;
            if op == "sandbox.release" {
                if !state.done {
                    return Err("sandbox-busy".into());
                }
                registry.remove(id);
                return Ok(Value::Null);
            }
            Ok(json!({"done":state.done,"result":state.result,"error":state.error}))
        }
        _ => Err("unknown_operation".into()),
    }
}
