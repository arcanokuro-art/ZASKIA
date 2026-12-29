//! Owned Linux managed-engine processes. Never registered as an agent tool.
use serde_json::Value;
#[cfg(target_os = "linux")]
mod linux {
    use super::Value;
    use serde_json::json;
    use std::{
        collections::HashMap,
        io::Read,
        path::{Path, PathBuf},
        process::{Child, Command, Stdio},
        sync::{
            atomic::{AtomicBool, Ordering},
            Arc, Mutex, OnceLock,
        },
        thread,
        time::{Duration, Instant},
    };
    struct State {
        done: bool,
        pid: Option<u32>,
        exit: Option<i32>,
        log: String,
        stdout: String,
        error: Option<String>,
        bytes: usize,
        overflow: bool,
    }
    struct Job {
        owner: Option<String>,
        cancelled: AtomicBool,
        state: Mutex<State>,
    }
    static JOBS: OnceLock<Mutex<HashMap<String, Arc<Job>>>> = OnceLock::new();
    fn jobs() -> &'static Mutex<HashMap<String, Arc<Job>>> {
        JOBS.get_or_init(Default::default)
    }
    fn exited(child: &Child) -> Result<bool, String> {
        // Observe without reaping: the PID cannot be reused before group cleanup.
        let mut info: libc::siginfo_t = unsafe { std::mem::zeroed() };
        let code = unsafe {
            libc::waitid(
                libc::P_PID,
                child.id(),
                &mut info,
                libc::WEXITED | libc::WNOHANG | libc::WNOWAIT,
            )
        };
        if code != 0 {
            let error = std::io::Error::last_os_error();
            if error.kind() == std::io::ErrorKind::Interrupted {
                return Ok(false);
            }
            return Err(if error.raw_os_error() == Some(libc::ECHILD) {
                "engine_process_reaped"
            } else {
                "engine_process_wait"
            }
            .into());
        }
        Ok(unsafe { info.si_pid() } != 0)
    }
    fn terminate(child: &mut Child, graceful: bool) {
        if matches!(exited(child),Err(error) if error=="engine_process_reaped") {
            return;
        }
        let pid = child.id() as i32;
        if graceful {
            if unsafe { libc::kill(-pid, libc::SIGTERM) } != 0 {
                let _ = child.kill();
            }
            let deadline = Instant::now() + Duration::from_secs(3);
            while Instant::now() < deadline && matches!(exited(child), Ok(false)) {
                thread::sleep(Duration::from_millis(20));
            }
        }
        // Root remains unreaped while terminating this owned process group.
        unsafe {
            libc::kill(-pid, libc::SIGKILL);
        }
        let _ = child.kill();
    }
    struct Owned {
        child: Child,
        reaped: bool,
    }
    impl Drop for Owned {
        fn drop(&mut self) {
            if !self.reaped {
                terminate(&mut self.child, false);
                let _ = self.child.wait();
            }
        }
    }
    fn resolve(executable: &str) -> Result<PathBuf, String> {
        let path = Path::new(executable);
        if path.is_absolute() {
            return if path.is_file() {
                Ok(path.to_path_buf())
            } else {
                Err("engine_requirement".into())
            };
        }
        if path.components().count() != 1 {
            return Err("engine_requirement".into());
        }
        for directory in std::env::split_paths(
            &std::env::var_os("PATH").unwrap_or_else(|| "/usr/bin:/bin".into()),
        ) {
            if !directory.is_absolute() {
                continue;
            }
            let path = directory.join(executable);
            if path.is_file() {
                return Ok(path);
            }
        }
        Err("engine_requirement".into())
    }
    fn collect(mut input: impl Read, job: Arc<Job>, full: bool, stdout: bool, capture: bool) {
        let mut block = [0u8; 4096];
        loop {
            let count = match input.read(&mut block) {
                Ok(0) => break,
                Ok(n) => n,
                Err(e) if e.kind() == std::io::ErrorKind::Interrupted => continue,
                Err(_) => break,
            };
            if !capture {
                continue;
            }
            let mut state = job.state.lock().unwrap_or_else(|e| e.into_inner());
            if full {
                state.bytes = state.bytes.saturating_add(count);
                if state.bytes > 4_000_000 {
                    state.overflow = true;
                    break;
                }
                if stdout {
                    state
                        .stdout
                        .push_str(&String::from_utf8_lossy(&block[..count]));
                }
            }
            state
                .log
                .push_str(&String::from_utf8_lossy(&block[..count]));
            if state.log.len() > 48000 {
                let mut start = state.log.len() - 36000;
                while !state.log.is_char_boundary(start) {
                    start += 1;
                }
                state.log.drain(..start);
            }
        }
    }
    fn run(job: &Arc<Job>, v: &Value) -> Result<i32, String> {
        use std::os::unix::process::ExitStatusExt;
        if job.cancelled.load(Ordering::Acquire) {
            return Err("engine_process_cancelled".into());
        }
        let launcher = Path::new(v["launcher"].as_str().ok_or("engine_launcher_missing")?);
        if !launcher.is_absolute() || !launcher.is_file() {
            return Err("engine_launcher_missing".into());
        }
        let executable = resolve(v["executable"].as_str().ok_or("engine_requirement")?)?;
        let cwd = Path::new(v["cwd"].as_str().ok_or("engine_directory")?)
            .canonicalize()
            .map_err(|_| "engine_directory")?;
        let args = v["arguments"]
            .as_array()
            .filter(|a| a.len() <= 256)
            .ok_or("engine_arguments")?;
        let args = args
            .iter()
            .map(|a| {
                a.as_str()
                    .filter(|s| s.len() <= 16384 && !s.contains('\0'))
                    .ok_or("engine_arguments")
            })
            .collect::<Result<Vec<_>, _>>()?;
        let root = crate::engine_storage::dispatch(
            &json!({"op":"engineStorage.root","path":v["cacheRoot"]}),
        )?;
        let root = root.as_str().ok_or("engine_directory")?;
        let seconds = v["timeoutSeconds"]
            .as_u64()
            .filter(|n| *n <= 1800 && (*n > 0 || v["server"] == true))
            .ok_or("engine_timeout")?;
        let mut command = Command::new(launcher);
        command
            .arg(executable)
            .args(args)
            .current_dir(cwd)
            .stdin(Stdio::null())
            .stdout(Stdio::piped())
            .stderr(Stdio::piped());
        for (key, value) in [
            ("GIT_CONFIG_NOSYSTEM", "1"),
            ("GIT_CONFIG_GLOBAL", "/dev/null"),
            ("PIP_CONFIG_FILE", "/dev/null"),
            ("PYTHONNOUSERSITE", "1"),
            ("PIP_NO_INPUT", "1"),
        ] {
            command.env(key, value);
        }
        for (key, part) in [
            ("PIP_CACHE_DIR", "cache/pip"),
            ("XDG_CACHE_HOME", "cache"),
            ("HF_HOME", "cache/huggingface"),
            ("TORCH_HOME", "cache/torch"),
        ] {
            command.env(key, Path::new(root).join(part));
        }
        if let Some(environment) = v["environment"].as_object() {
            for (key, value) in environment {
                if ![
                    "OLLAMA_HOST",
                    "OLLAMA_MODELS",
                    "PYTHONNOUSERSITE",
                    "XDG_CACHE_HOME",
                    "HF_HOME",
                    "TORCH_HOME",
                ]
                .contains(&key.as_str())
                {
                    return Err("engine_environment".into());
                }
                command.env(
                    key,
                    value
                        .as_str()
                        .filter(|s| !s.contains('\0'))
                        .ok_or("engine_environment")?,
                );
            }
        }
        // Dart/other hosts may block or ignore signals in the spawning thread.
        // Reset only the child, using async-signal-safe syscalls before exec.
        let owner_pid = unsafe { libc::getpid() };
        unsafe {
            use std::os::unix::process::CommandExt;
            command.pre_exec(move || {
                if libc::prctl(libc::PR_SET_PDEATHSIG, libc::SIGKILL) != 0
                    || libc::getppid() != owner_pid
                {
                    return Err(std::io::Error::from_raw_os_error(libc::ECHILD));
                }
                let mut mask: libc::sigset_t = std::mem::zeroed();
                if libc::sigemptyset(&mut mask) != 0
                    || libc::sigprocmask(libc::SIG_SETMASK, &mask, std::ptr::null_mut()) != 0
                {
                    return Err(std::io::Error::last_os_error());
                }
                let mut action: libc::sigaction = std::mem::zeroed();
                action.sa_sigaction = libc::SIG_DFL;
                if libc::sigemptyset(&mut action.sa_mask) != 0 {
                    return Err(std::io::Error::last_os_error());
                }
                for signal in [libc::SIGTERM, libc::SIGINT, libc::SIGPIPE] {
                    if libc::sigaction(signal, &action, std::ptr::null_mut()) != 0 {
                        return Err(std::io::Error::last_os_error());
                    }
                }
                Ok(())
            });
        }
        let child = command.spawn().map_err(|_| "engine_process_start")?;
        let mut owned = Owned {
            child,
            reaped: false,
        };
        job.state.lock().map_err(|_| "engine_process_state")?.pid = Some(owned.child.id());
        let stdout = owned.child.stdout.take().ok_or("engine_process_pipe")?;
        let stderr = owned.child.stderr.take().ok_or("engine_process_pipe")?;
        let full = v["captureAll"] == true || v["validateTar"] == true;
        let capture = v["server"] != true;
        let out_job = job.clone();
        let out = thread::Builder::new()
            .name("zaskia-managed-out".into())
            .spawn(move || collect(stdout, out_job, full, true, capture))
            .map_err(|_| "engine_process_worker")?;
        let err_job = job.clone();
        let err = thread::Builder::new()
            .name("zaskia-managed-err".into())
            .spawn(move || collect(stderr, err_job, full, false, capture));
        let err = match err {
            Ok(err) => err,
            Err(_) => {
                terminate(&mut owned.child, false);
                let _ = owned.child.wait();
                owned.reaped = true;
                let _ = out.join();
                return Err("engine_process_worker".into());
            }
        };
        let started = Instant::now();
        let mut failure = None;
        loop {
            let overflow = job
                .state
                .lock()
                .map_err(|_| "engine_process_state")?
                .overflow;
            if job.cancelled.load(Ordering::Acquire) {
                failure = Some("engine_process_cancelled");
                terminate(&mut owned.child, true);
                break;
            }
            if overflow {
                failure = Some("engine_process_output_limit");
                terminate(&mut owned.child, false);
                break;
            }
            if seconds > 0 && started.elapsed() >= Duration::from_secs(seconds) {
                failure = Some("engine_process_timeout");
                terminate(&mut owned.child, true);
                break;
            }
            match exited(&owned.child) {
                Ok(true) => {
                    terminate(&mut owned.child, false);
                    break;
                }
                Ok(false) => thread::sleep(Duration::from_millis(20)),
                Err(error) => {
                    if error == "engine_process_reaped" {
                        owned.reaped = true;
                        return Err(error);
                    }
                    failure = Some("engine_process_wait");
                    terminate(&mut owned.child, false);
                    break;
                }
            }
        }
        let status = owned.child.wait().map_err(|_| "engine_process_wait")?;
        owned.reaped = true;
        let _ = out.join();
        let _ = err.join();
        job.state.lock().map_err(|_| "engine_process_state")?.exit = Some(
            status
                .code()
                .unwrap_or_else(|| -status.signal().unwrap_or(1)),
        );
        if let Some(failure) = failure {
            return Err(failure.into());
        }
        if v["validateTar"] == true && status.success() {
            let listing =
                std::mem::take(&mut job.state.lock().map_err(|_| "engine_process_state")?.stdout);
            crate::engine_storage::dispatch(
                &json!({"op":"engineStorage.validateTarListing","listing":listing}),
            )?;
        }
        Ok(status
            .code()
            .unwrap_or_else(|| -status.signal().unwrap_or(1)))
    }
    pub fn dispatch(v: &Value) -> Result<Value, String> {
        match v["op"].as_str() {
            Some("engineProcess.start") => {
                if v["allowNetwork"] != true {
                    return Err("network_disabled".into());
                }
                let mut random = [0u8; 16];
                getrandom::getrandom(&mut random).map_err(|_| "engine_random")?;
                let id = format!("{:032x}", u128::from_be_bytes(random));
                let owner = if v["server"] == true {
                    let kind = v["engineKind"]
                        .as_str()
                        .filter(|s| matches!(*s, "ollama" | "comfy"))
                        .ok_or("engine_kind")?;
                    let root = v["cacheRoot"].as_str().ok_or("engine_directory")?;
                    Some(format!("{root}\0{kind}"))
                } else {
                    None
                };
                let job = Arc::new(Job {
                    owner: owner.clone(),
                    cancelled: AtomicBool::new(false),
                    state: Mutex::new(State {
                        done: false,
                        pid: None,
                        exit: None,
                        log: String::new(),
                        stdout: String::new(),
                        error: None,
                        bytes: 0,
                        overflow: false,
                    }),
                });
                let mut registry = jobs().lock().map_err(|_| "engine_process_state")?;
                if let Some(owner) = &owner {
                    for other in registry.values() {
                        if other.owner.as_ref() == Some(owner)
                            && !other.state.lock().map_err(|_| "engine_process_state")?.done
                        {
                            return Err("engine_process_busy".into());
                        }
                    }
                }
                if registry.len() >= 8 {
                    return Err("engine_process_busy".into());
                }
                if registry.contains_key(&id) {
                    return Err("engine_random".into());
                }
                registry.insert(id.clone(), job.clone());
                drop(registry);
                let input = v.clone();
                if thread::Builder::new()
                    .name("zaskia-managed-owner".into())
                    .spawn(move || {
                        let result = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
                            run(&job, &input)
                        }))
                        .unwrap_or_else(|_| Err("engine_process_worker".into()));
                        let mut state = job.state.lock().unwrap_or_else(|e| e.into_inner());
                        match result {
                            Ok(code) => state.exit = Some(code),
                            Err(error) => state.error = Some(error),
                        }
                        state.done = true;
                    })
                    .is_err()
                {
                    jobs()
                        .lock()
                        .map_err(|_| "engine_process_state")?
                        .remove(&id);
                    return Err("engine_process_worker".into());
                }
                Ok(json!({"id":id}))
            }
            Some(
                op @ ("engineProcess.poll" | "engineProcess.cancel" | "engineProcess.release"),
            ) => {
                let id = v["id"].as_str().ok_or("engine_process_state")?;
                let mut registry = jobs().lock().map_err(|_| "engine_process_state")?;
                let job = registry.get(id).ok_or("engine_process_state")?.clone();
                if op == "engineProcess.cancel" {
                    job.cancelled.store(true, Ordering::Release);
                    return Ok(Value::Null);
                }
                let state = job.state.lock().map_err(|_| "engine_process_state")?;
                if op == "engineProcess.release" {
                    if !state.done {
                        return Err("engine_process_busy".into());
                    }
                    registry.remove(id);
                    return Ok(Value::Null);
                }
                Ok(
                    json!({"done":state.done,"pid":state.pid,"exitCode":state.exit,"log":state.log,"stdout":if state.done{json!(state.stdout)}else{Value::Null},"error":state.error}),
                )
            }
            _ => Err("unknown_operation".into()),
        }
    }
}
pub fn dispatch(v: &Value) -> Result<Value, String> {
    #[cfg(target_os = "linux")]
    {
        linux::dispatch(v)
    }
    #[cfg(not(target_os = "linux"))]
    {
        let _ = v;
        Err("engine_process_unsupported".into())
    }
}
