//! Owned, bounded PDF decoder process. Not a general-purpose process tool.
use crate::process_job;
use serde_json::{json, Value};
use std::{
    io::{Read, Write},
    path::Path,
    process::{Child, ChildStdin, Command, Stdio},
    sync::{mpsc, Mutex, OnceLock},
    time::{Duration, Instant},
};
static DECODER: OnceLock<Mutex<()>> = OnceLock::new();
struct Owner {
    child: Child,
    _job: process_job::Job,
    input: Option<ChildStdin>,
}
impl Drop for Owner {
    fn drop(&mut self) {
        let _ = self.child.kill();
        let _ = self.child.wait();
    }
}
pub fn read(v: &Value) -> Result<Value, String> {
    let _serial = DECODER
        .get_or_init(|| Mutex::new(()))
        .lock()
        .map_err(|_| "pdf_lock_failed")?;
    let worker = Path::new(v["worker"].as_str().ok_or("pdf_worker_unavailable")?)
        .canonicalize()
        .map_err(|_| "pdf_worker_unavailable")?;
    let path = Path::new(v["path"].as_str().ok_or("pdf_unreadable")?)
        .canonicalize()
        .map_err(|_| "pdf_unreadable")?;
    if !worker.is_file() {
        return Err("pdf_worker_unavailable".into());
    }
    let job = process_job::create_limited(256 * 1024 * 1024)?;
    let mut command = Command::new(worker);
    command
        .arg("--owned")
        .arg(path)
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .env_clear();
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        command.creation_flags(windows_sys::Win32::System::Threading::CREATE_NO_WINDOW);
        if let Some(system) = std::env::var_os("SystemRoot") {
            command.env("SystemRoot", system);
        }
    }
    let child = command.spawn().map_err(|_| "pdf_worker_unavailable")?;
    let mut owner = Owner {
        child,
        _job: job,
        input: None,
    };
    process_job::attach(&owner._job, &owner.child)?;
    owner.input = owner.child.stdin.take();
    let mut stdout = owner.child.stdout.take().ok_or("pdf_worker_pipe")?;
    owner
        .input
        .as_mut()
        .ok_or("pdf_worker_pipe")?
        .write_all(&[1])
        .map_err(|_| "pdf_worker_pipe")?;
    let (sender, receiver) = mpsc::channel();
    std::thread::spawn(move || {
        let mut bytes = Vec::new();
        let result = stdout
            .by_ref()
            .take(8 * 1024 * 1024 + 1)
            .read_to_end(&mut bytes)
            .map(|_| bytes);
        let _ = sender.send(result);
    });
    let deadline = Instant::now() + Duration::from_secs(31);
    let bytes = receiver
        .recv_timeout(Duration::from_secs(30))
        .map_err(|_| "pdf_timeout")?
        .map_err(|_| "pdf_worker_output")?;
    if bytes.len() > 8 * 1024 * 1024 {
        return Err("pdf_output_limit".into());
    }
    let status = loop {
        if let Some(status) = owner.child.try_wait().map_err(|_| "pdf_worker_exit")? {
            break status;
        }
        if Instant::now() >= deadline {
            return Err("pdf_timeout".into());
        }
        std::thread::sleep(Duration::from_millis(10));
    };
    let result: Value = serde_json::from_slice(&bytes).map_err(|_| "pdf_worker_failed")?;
    if !status.success() || result["ok"] != true {
        let code = result["error"].as_str().unwrap_or("pdf_worker_failed");
        return Err(if code.starts_with("pdf_") && code.len() < 64 {
            code.to_owned()
        } else {
            "pdf_worker_failed".into()
        });
    }
    let pages = result["pages"]
        .as_array()
        .filter(|p| p.len() <= 100)
        .ok_or("pdf_output_limit")?;
    let mut chars = 0usize;
    for p in pages {
        let text = p.as_str().ok_or("pdf_output_invalid")?;
        chars += text.encode_utf16().count();
        if chars > 1_000_000 {
            return Err("pdf_text_limit".into());
        }
    }
    Ok(json!(pages))
}

/// Fixed Poppler adapter on Linux. No shell, inherited stdin or unbounded output.
pub fn read_poppler(path: &Path) -> Result<Value, String> {
    let _serial = DECODER
        .get_or_init(|| Mutex::new(()))
        .lock()
        .map_err(|_| "pdf_lock_failed")?;
    let path = path.canonicalize().map_err(|_| "pdf_unreadable")?;
    let job = process_job::create_limited(256 * 1024 * 1024)?;
    let child = Command::new("pdftotext")
        .args(["-f", "1", "-l", "100", "-layout", "-enc", "UTF-8"])
        .arg(path)
        .arg("-")
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
        .map_err(|_| "pdf_worker_unavailable")?;
    let mut owner = Owner {
        child,
        _job: job,
        input: None,
    };
    process_job::attach(&owner._job, &owner.child)?;
    let stdout = owner.child.stdout.take().ok_or("pdf_worker_pipe")?;
    let (sender, receiver) = mpsc::channel();
    let reader = std::thread::Builder::new()
        .name("zaskia-poppler".into())
        .spawn(move || {
            let mut bytes = Vec::new();
            let result = stdout
                .take(8 * 1024 * 1024 + 1)
                .read_to_end(&mut bytes)
                .map(|_| bytes);
            let _ = sender.send(result);
        })
        .map_err(|_| "pdf_worker_pipe")?;
    let received = receiver.recv_timeout(Duration::from_secs(30));
    if received.is_err() {
        drop(owner);
        let _ = reader.join();
        return Err("pdf_timeout".into());
    }
    let bytes = received
        .map_err(|_| "pdf_timeout")?
        .map_err(|_| "pdf_worker_output")?;
    let _ = reader.join();
    if bytes.len() > 8 * 1024 * 1024 {
        return Err("pdf_output_limit".into());
    }
    let deadline = Instant::now() + Duration::from_secs(1);
    let status = loop {
        if let Some(status) = owner.child.try_wait().map_err(|_| "pdf_worker_exit")? {
            break status;
        }
        if Instant::now() >= deadline {
            return Err("pdf_timeout".into());
        }
        std::thread::sleep(Duration::from_millis(10));
    };
    if !status.success() {
        return Err("pdf_worker_failed".into());
    }
    Ok(json!(String::from_utf8_lossy(&bytes)
        .split('\u{c}')
        .take(100)
        .collect::<Vec<_>>()))
}
