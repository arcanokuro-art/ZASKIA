//! Owned, cancellable streaming transfers. No model data crosses the JSON ABI.
use reqwest::{header, redirect, Client, Url};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use std::{
    collections::HashMap,
    fs::{self, File, OpenOptions},
    io::{Read, Seek, SeekFrom, Write},
    path::{Path, PathBuf},
    sync::{
        atomic::{AtomicBool, Ordering},
        Arc, Mutex, OnceLock,
    },
    time::Duration,
};
use tokio::sync::Notify;

const BLOCK: usize = 64 * 1024;
const MAX_JOBS: usize = 16;
const RESERVE: u64 = 64 * 1024 * 1024;
static JOBS: OnceLock<Mutex<HashMap<String, Arc<Job>>>> = OnceLock::new();
static RUNTIME: OnceLock<Result<tokio::runtime::Runtime, String>> = OnceLock::new();
fn jobs() -> &'static Mutex<HashMap<String, Arc<Job>>> {
    JOBS.get_or_init(Default::default)
}
pub(crate) fn runtime() -> Result<&'static tokio::runtime::Runtime, String> {
    RUNTIME
        .get_or_init(|| {
            tokio::runtime::Builder::new_multi_thread()
                .worker_threads(2)
                .max_blocking_threads(4)
                .thread_name("zaskia-network")
                .enable_all()
                .build()
                .map_err(|_| "transfer_runtime".into())
        })
        .as_ref()
        .map_err(Clone::clone)
}

struct Progress {
    phase: &'static str,
    received: u64,
    total: Option<u64>,
    error: Option<String>,
    http_status: Option<u16>,
    file_stamp: Option<Value>,
}
struct Job {
    path: PathBuf,
    cancelled: AtomicBool,
    done: AtomicBool,
    wake: Notify,
    progress: Mutex<Progress>,
}
impl Job {
    fn check(&self) -> Result<(), String> {
        if self.cancelled.load(Ordering::Acquire) {
            Err("transfer_cancelled".into())
        } else {
            Ok(())
        }
    }
    async fn cancellation(&self) {
        while !self.cancelled.load(Ordering::Acquire) {
            self.wake.notified().await;
        }
    }
    fn update(&self, phase: &'static str, received: u64, total: Option<u64>) {
        let mut p = self.progress.lock().unwrap_or_else(|e| e.into_inner());
        p.phase = phase;
        p.received = received;
        p.total = total;
    }
    fn finish(&self, result: Result<(), String>) {
        let mut p = self.progress.lock().unwrap_or_else(|e| e.into_inner());
        if self.cancelled.load(Ordering::Acquire) {
            p.phase = "cancelled";
            p.error = Some("transfer_cancelled".into());
        } else if let Err(error) = result {
            p.phase = "failed";
            p.error = Some(error);
        } else {
            p.phase = "completed";
        }
        self.done.store(true, Ordering::Release);
    }
    fn snapshot(&self) -> Value {
        let p = self.progress.lock().unwrap_or_else(|e| e.into_inner());
        json!({"phase":p.phase,"received":p.received,"total":p.total,
            "error":p.error,"httpStatus":p.http_status,"fileStamp":p.file_stamp,"done":self.done.load(Ordering::Acquire)})
    }
}

struct Input {
    url: Url,
    expected: Option<u64>,
    sha: Option<String>,
    gguf: bool,
    free: Option<u64>,
}

fn io<T>(result: std::io::Result<T>) -> Result<T, String> {
    result.map_err(|_| "transfer_io".into())
}

fn validate_url(url: &Url) -> bool {
    matches!(url.scheme(), "http" | "https")
        && url.host_str().is_some()
        && url.username().is_empty()
        && url.password().is_none()
        && url.fragment().is_none()
}

fn available_space(path: &Path) -> Option<u64> {
    let mut current = path;
    loop {
        if current.exists() {
            return fs4::available_space(current)
                .ok()
                .map(|n| n.min(i64::MAX as u64));
        }
        current = current.parent()?;
    }
}

pub(crate) fn regular_metadata(path: &Path) -> Result<Option<fs::Metadata>, String> {
    match fs::symlink_metadata(path) {
        Ok(m) if m.is_file() && !m.file_type().is_symlink() => {
            #[cfg(windows)]
            {
                use std::os::windows::fs::MetadataExt;
                if m.file_attributes() & 0x400 != 0 {
                    return Err("transfer_io".into());
                }
            }
            Ok(Some(m))
        }
        Ok(_) => Err("transfer_io".into()),
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(None),
        Err(_) => Err("transfer_io".into()),
    }
}

pub(crate) fn open_file(path: &Path, write: bool, create: bool) -> Result<File, String> {
    let mut options = OpenOptions::new();
    options.read(true).write(write).truncate(false);
    if create {
        options.create_new(true);
    }
    #[cfg(unix)]
    {
        use std::os::unix::fs::OpenOptionsExt;
        options.custom_flags(libc::O_NOFOLLOW | libc::O_NONBLOCK);
    }
    #[cfg(windows)]
    {
        use std::os::windows::fs::{MetadataExt, OpenOptionsExt};
        options.custom_flags(0x00200000); // FILE_FLAG_OPEN_REPARSE_POINT
        let file = io(options.open(path))?;
        let metadata = io(file.metadata())?;
        if !metadata.is_file() || metadata.file_attributes() & 0x400 != 0 {
            return Err("transfer_io".into());
        }
        lock_file(&file, write)?;
        return Ok(file);
    }
    #[cfg(not(windows))]
    {
        let file = io(options.open(path))?;
        if !io(file.metadata())?.is_file() {
            return Err("transfer_io".into());
        }
        lock_file(&file, write)?;
        Ok(file)
    }
}

/// Unlink/rename authorization needs an exclusive lock but no write access to
/// file contents (a user may remove a read-only file from a writable folder).
pub(crate) fn open_exclusive_read(path: &Path) -> Result<File, String> {
    let file = open_file(path, false, false)?;
    fs4::fs_std::FileExt::unlock(&file).map_err(|_| "transfer_io")?;
    lock_file(&file, true)?;
    Ok(file)
}

fn unchanged(before: Option<&fs::Metadata>, after: &fs::Metadata) -> bool {
    let Some(before) = before else {
        return after.len() == 0;
    };
    if before.len() != after.len() || before.modified().ok() != after.modified().ok() {
        return false;
    }
    #[cfg(unix)]
    {
        use std::os::unix::fs::MetadataExt;
        if before.dev() != after.dev() || before.ino() != after.ino() {
            return false;
        }
    }
    #[cfg(windows)]
    {
        use std::os::windows::fs::MetadataExt;
        if before.creation_time() != after.creation_time() {
            return false;
        }
    }
    true
}

#[cfg(windows)]
fn file_identity(file: &File) -> Result<(u32, u64), String> {
    use std::os::windows::io::AsRawHandle;
    use windows_sys::Win32::Storage::FileSystem::{
        GetFileInformationByHandle, BY_HANDLE_FILE_INFORMATION,
    };
    // The File owns a valid handle; this API initializes the plain output struct.
    let mut info = unsafe { std::mem::zeroed::<BY_HANDLE_FILE_INFORMATION>() };
    if unsafe { GetFileInformationByHandle(file.as_raw_handle(), &mut info) } == 0 {
        return Err("transfer_io".into());
    }
    Ok((
        info.dwVolumeSerialNumber,
        ((info.nFileIndexHigh as u64) << 32) | info.nFileIndexLow as u64,
    ))
}

fn lock_file(file: &File, write: bool) -> Result<(), String> {
    let result = if write {
        fs4::fs_std::FileExt::try_lock_exclusive(file)
    } else {
        fs4::fs_std::FileExt::try_lock_shared(file)
    };
    let acquired = result.map_err(|error| -> String {
        if error.kind() == std::io::ErrorKind::WouldBlock {
            "transfer_busy".into()
        } else {
            "transfer_io".into()
        }
    })?;
    if acquired {
        Ok(())
    } else {
        Err("transfer_busy".into())
    }
}

fn start(request: &Value) -> Result<Value, String> {
    // Validation precedes directory creation, truncation and network activity.
    let validated = crate::transfer::dispatch(&json!({"op":"transfer.validate",
        "expectedSize":request["expectedSize"],"sha":request["sha"]}))?;
    let url = Url::parse(
        request["url"]
            .as_str()
            .filter(|s| s.len() <= 16_384)
            .ok_or("transfer_invalid_url")?,
    )
    .map_err(|_| "transfer_invalid_url")?;
    if !validate_url(&url) {
        return Err("transfer_invalid_url".into());
    }
    let input = Input {
        url,
        expected: request["expectedSize"].as_u64(),
        sha: validated["sha"].as_str().map(str::to_owned),
        gguf: request["gguf"].as_bool().unwrap_or(false),
        free: if request["freeBytes"].is_null() {
            None
        } else {
            Some(
                request["freeBytes"]
                    .as_u64()
                    .filter(|n| *n <= i64::MAX as u64)
                    .ok_or("transfer_invalid_size")?,
            )
        },
    };
    let runtime = runtime()?;
    let raw = Path::new(request["path"].as_str().ok_or("transfer_io")?);
    if !raw.is_absolute() {
        return Err("transfer_io".into());
    }
    let parent = raw.parent().ok_or("transfer_io")?;
    let filename = raw.file_name().ok_or("transfer_io")?;
    io(fs::create_dir_all(parent))?;
    let path = io(parent.canonicalize())?.join(filename);
    let initial = regular_metadata(&path)?.map(|m| m.len()).unwrap_or(0);
    let initial = if input.expected.is_some_and(|n| initial > n) {
        0
    } else {
        initial
    };
    let job = Arc::new(Job {
        path,
        cancelled: AtomicBool::new(false),
        done: AtomicBool::new(false),
        wake: Notify::new(),
        progress: Mutex::new(Progress {
            phase: "connecting",
            received: initial,
            total: input.expected,
            error: None,
            http_status: None,
            file_stamp: None,
        }),
    });
    let mut random = [0u8; 16];
    getrandom::getrandom(&mut random).map_err(|_| "transfer_random")?;
    let id = format!("{:032x}", u128::from_be_bytes(random));
    {
        let mut registry = jobs().lock().map_err(|_| "transfer_state")?;
        if registry.len() >= MAX_JOBS {
            return Err("transfer_limit".into());
        }
        if registry.contains_key(&id) {
            return Err("transfer_random".into());
        }
        if registry
            .values()
            .any(|j| j.path == job.path && !j.done.load(Ordering::Acquire))
        {
            return Err("transfer_busy".into());
        }
        registry.insert(id.clone(), job.clone());
    }
    let owned = job.clone();
    if std::thread::Builder::new()
        .name("zaskia-download".into())
        .spawn(move || {
            let result = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
                runtime.block_on(run(&owned, input))
            }))
            .unwrap_or_else(|_| Err("transfer_failed".into()));
            // run's file and response have dropped before publishing done.
            owned.finish(result);
        })
        .is_err()
    {
        jobs().lock().map_err(|_| "transfer_state")?.remove(&id);
        return Err("transfer_runtime".into());
    }
    Ok(json!({"id":id}))
}

// Compare content as well as metadata: NTFS timestamps can be cached/coarse,
// and another writer can deliberately preserve mtime. Bounded-memory, cancellable.
fn fingerprint(job: &Job, file: &mut File) -> Result<[u8; 32], String> {
    io(file.seek(SeekFrom::Start(0)))?;
    let mut digest = Sha256::new();
    let mut buffer = [0u8; BLOCK];
    loop {
        job.check()?;
        let read = io(file.read(&mut buffer))?;
        if read == 0 {
            break;
        }
        digest.update(&buffer[..read]);
    }
    Ok(digest.finalize().into())
}

async fn run(job: &Job, input: Input) -> Result<(), String> {
    job.check()?;
    let metadata = regular_metadata(&job.path)?;
    #[cfg(windows)]
    let baseline = if metadata.is_some() {
        Some(file_identity(&open_file(&job.path, false, false)?)?)
    } else {
        None
    };
    let existing = metadata.as_ref().map(fs::Metadata::len).unwrap_or(0);
    let complete = metadata.is_some() && input.expected == Some(existing);
    // Release this shared lock before HTTP so cancellation remains responsive and
    // independent edits remain possible; recheck under the exclusive lock below.
    let baseline_hash = if !complete && metadata.is_some() {
        Some(fingerprint(job, &mut open_file(&job.path, false, false)?)?)
    } else {
        None
    };
    let mut file;
    if complete {
        file = open_file(&job.path, false, false)?;
        #[cfg(windows)]
        if baseline.is_some_and(|id| file_identity(&file).ok() != Some(id)) {
            return Err("transfer_conflict".into());
        }
        if !unchanged(metadata.as_ref(), &io(file.metadata())?) {
            return Err("transfer_conflict".into());
        }
        job.update("verifying", existing, input.expected);
    } else {
        let offset = if input.expected.is_some_and(|n| existing > n) {
            0
        } else {
            existing
        };
        let policy = redirect::Policy::custom(|attempt| {
            let downgrade = attempt.url().scheme() == "http"
                && attempt.previous().iter().any(|u| u.scheme() == "https");
            if !validate_url(attempt.url()) || downgrade || attempt.previous().len() >= 10 {
                attempt.error("transfer_redirect")
            } else {
                attempt.follow()
            }
        });
        let client = Client::builder()
            .no_proxy()
            .referer(false)
            .no_gzip()
            .no_brotli()
            .no_deflate()
            .no_zstd()
            .redirect(policy)
            .connect_timeout(Duration::from_secs(20))
            .pool_max_idle_per_host(0)
            .build()
            .map_err(|_| "transfer_runtime")?;
        let mut request = client
            .get(input.url)
            .header(header::ACCEPT_ENCODING, "identity");
        if offset > 0 {
            request = request.header(header::RANGE, format!("bytes={offset}-"));
        }
        let mut response = tokio::select! {
            biased;
            _ = job.cancellation() => return Err("transfer_cancelled".into()),
            response = tokio::time::timeout(Duration::from_secs(45),request.send()) =>
                response.map_err(|_| "transfer_timeout")?.map_err(|_| "transfer_network")?,
        };
        job.check()?;
        let status = response.status().as_u16();
        job.progress
            .lock()
            .map_err(|_| "transfer_state")?
            .http_status = Some(status);
        let header_text = |name| {
            response
                .headers()
                .get(name)
                .map(|v| v.to_str().map(str::to_owned))
                .transpose()
                .map_err(|_| "transfer_invalid_range")
        };
        let plan = crate::transfer::dispatch(&json!({"op":"transfer.plan","offset":offset,
            "expectedSize":input.expected,"status":status,"contentLength":response.content_length(),
            "range":header_text(header::CONTENT_RANGE)?,"encoding":header_text(header::CONTENT_ENCODING)?}))?;
        let offset = plan["offset"].as_u64().ok_or("transfer_invalid_range")?;
        let total = plan["total"].as_u64();
        let free = match (
            input.free,
            available_space(job.path.parent().ok_or("transfer_io")?),
        ) {
            (Some(a), Some(b)) => Some(a.min(b)),
            (a, b) => a.or(b),
        };
        if let Some(free) = free {
            let remaining = total.map(|n| n - offset).unwrap_or(0);
            if free < remaining || free - remaining < RESERVE {
                return Err("transfer_no_space".into());
            }
        }
        job.check()?;
        file = open_file(&job.path, true, metadata.is_none())?;
        #[cfg(windows)]
        if baseline.is_some_and(|id| file_identity(&file).ok() != Some(id)) {
            return Err("transfer_conflict".into());
        }
        // Do not overwrite a partial modified independently while HTTP was pending.
        if !unchanged(metadata.as_ref(), &io(file.metadata())?) {
            return Err("transfer_conflict".into());
        }
        if let Some(expected) = baseline_hash {
            if fingerprint(job, &mut file)? != expected {
                return Err("transfer_conflict".into());
            }
        }
        if offset == 0 {
            io(file.set_len(0))?;
        }
        io(file.seek(SeekFrom::Start(offset)))?;
        let mut received = offset;
        let mut checked_at = received;
        job.update("downloading", received, total);
        loop {
            job.check()?;
            let chunk = tokio::select! {
                biased;
                _ = job.cancellation() => return Err("transfer_cancelled".into()),
                chunk = tokio::time::timeout(Duration::from_secs(120),response.chunk()) =>
                    chunk.map_err(|_| "transfer_timeout")?.map_err(|_| "transfer_network")?,
            };
            let Some(chunk) = chunk else {
                break;
            };
            if total.is_some_and(|n| chunk.len() as u64 > n.saturating_sub(received)) {
                // Roll back bytes from this response: an overlong response must
                // never leave a complete-looking partial for a later retry.
                io(file.set_len(offset))?;
                job.update("downloading", offset, total);
                return Err("transfer_exceeded".into());
            }
            for block in chunk.chunks(BLOCK) {
                job.check()?;
                io(file.write_all(block))?;
                received = received
                    .checked_add(block.len() as u64)
                    .filter(|n| *n <= i64::MAX as u64)
                    .ok_or("transfer_exceeded")?;
                job.update("downloading", received, total);
                if received - checked_at >= 8 * 1024 * 1024 {
                    if let Some(free) = available_space(job.path.parent().ok_or("transfer_io")?) {
                        let remaining = total.map(|n| n - received).unwrap_or(0);
                        if free < remaining || free - remaining < RESERVE {
                            return Err("transfer_no_space".into());
                        }
                    }
                    checked_at = received;
                }
            }
        }
        job.check()?;
        io(file.sync_all())?;
        if total.is_some_and(|n| n != received) {
            return Err("transfer_incomplete".into());
        }
        job.update("verifying", received, total.or(Some(received)));
    }
    if let Some(expected_hash) = input.sha {
        io(file.seek(SeekFrom::Start(0)))?;
        let mut digest = Sha256::new();
        let mut buffer = [0u8; BLOCK];
        loop {
            job.check()?;
            let read = io(file.read(&mut buffer))?;
            if read == 0 {
                break;
            }
            digest.update(&buffer[..read]);
        }
        job.check()?;
        let actual = format!("{:x}", digest.finalize());
        if actual != expected_hash {
            drop(file);
            io(fs::remove_file(&job.path))?;
            return Err("transfer_hash_mismatch".into());
        }
    }
    if input.gguf {
        job.check()?;
        io(file.seek(SeekFrom::Start(0)))?;
        let mut magic = [0u8; 4];
        if file.read_exact(&mut magic).is_err() || &magic != b"GGUF" {
            drop(file);
            io(fs::remove_file(&job.path))?;
            return Err("transfer_not_gguf".into());
        }
    }
    job.check()?;
    job.progress
        .lock()
        .map_err(|_| "transfer_state")?
        .file_stamp = Some(file_stamp(&file)?);
    Ok(())
}

pub(crate) fn file_stamp(file: &File) -> Result<Value, String> {
    let metadata = io(file.metadata())?;
    let mut result = json!({"bytes":metadata.len()});
    #[cfg(unix)]
    {
        use std::os::unix::fs::MetadataExt;
        let modified = io(metadata.modified())?;
        let (sign, nanos) = match modified.duration_since(std::time::UNIX_EPOCH) {
            Ok(v) => ("", v.as_nanos()),
            Err(v) => ("-", v.duration().as_nanos()),
        };
        result["device"] = json!(metadata.dev().to_string());
        result["inode"] = json!(metadata.ino().to_string());
        result["modified"] = json!(format!("{sign}{nanos}"));
    }
    #[cfg(windows)]
    {
        // Windows write times may be cached until a writer closes. File identity
        // and size remain stable across that close and detect native replacements.
        let (volume, index) = file_identity(file)?;
        result["volume"] = json!(volume);
        result["index"] = json!(index.to_string());
    }
    Ok(result)
}

pub fn dispatch(request: &Value) -> Result<Value, String> {
    match request["op"].as_str() {
        Some("transfer.start") => start(request),
        Some("transfer.freeSpace") => Ok(json!(available_space(Path::new(
            request["path"].as_str().ok_or("transfer_io")?
        )))),
        Some(op @ ("transfer.poll" | "transfer.cancel" | "transfer.release")) => {
            let id = request["id"].as_str().ok_or("transfer_unknown")?;
            let mut registry = jobs().lock().map_err(|_| "transfer_state")?;
            let job = registry.get(id).ok_or("transfer_unknown")?;
            if op == "transfer.cancel" {
                job.cancelled.store(true, Ordering::Release);
                job.wake.notify_one();
            }
            if op == "transfer.release" {
                if !job.done.load(Ordering::Acquire) {
                    return Err("transfer_busy".into());
                }
                registry.remove(id);
                return Ok(Value::Null);
            }
            Ok(job.snapshot())
        }
        _ => Err("unknown_operation".into()),
    }
}
