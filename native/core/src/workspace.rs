//! User-selected workspace capability and bounded file operations. No permissions
//! are granted here: the tool registry obtains approval before starting a job.
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use std::{
    collections::{HashMap, HashSet, VecDeque},
    fs::{self, OpenOptions},
    io::{Read, Write},
    path::{Component, Path, PathBuf},
    sync::{
        atomic::{AtomicBool, Ordering},
        Arc, Mutex, OnceLock,
    },
};
const LIMIT: usize = 65536;
static WRITES: OnceLock<Mutex<HashSet<String>>> = OnceLock::new();
static JOBS: OnceLock<Mutex<HashMap<String, Arc<Job>>>> = OnceLock::new();
fn jobs() -> &'static Mutex<HashMap<String, Arc<Job>>> {
    JOBS.get_or_init(Default::default)
}
fn io<T>(v: std::io::Result<T>) -> Result<T, String> {
    v.map_err(|e| match e.kind() {
        std::io::ErrorKind::NotFound => "workspace-missing".into(),
        std::io::ErrorKind::PermissionDenied => "permission-denied".into(),
        _ => "workspace-io".into(),
    })
}
fn token() -> Result<String, String> {
    let mut b = [0u8; 16];
    getrandom::getrandom(&mut b).map_err(|_| "workspace-random")?;
    Ok(format!("{:032x}", u128::from_be_bytes(b)))
}
fn linked(meta: &fs::Metadata) -> bool {
    #[cfg(windows)]
    {
        use std::os::windows::fs::MetadataExt;
        if meta.file_attributes() & 0x400 != 0 {
            return true;
        }
    }
    meta.file_type().is_symlink()
}
pub(crate) fn identity(root: &Path) -> Result<String, String> {
    let meta = io(fs::symlink_metadata(root))?;
    if !meta.is_dir() || linked(&meta) {
        return Err("workspace-changed".into());
    }
    #[cfg(unix)]
    {
        use std::os::unix::fs::MetadataExt;
        Ok(format!("{}:{}", meta.dev(), meta.ino()))
    }
    #[cfg(windows)]
    {
        use std::os::windows::{fs::OpenOptionsExt, io::AsRawHandle};
        use windows_sys::Win32::Storage::FileSystem::{
            GetFileInformationByHandle, BY_HANDLE_FILE_INFORMATION,
        };
        let file = io(OpenOptions::new()
            .read(true)
            .custom_flags(0x02200000)
            .open(root))?;
        let mut info = unsafe { std::mem::zeroed::<BY_HANDLE_FILE_INFORMATION>() };
        if unsafe { GetFileInformationByHandle(file.as_raw_handle(), &mut info) } == 0 {
            return Err("workspace-io".into());
        }
        Ok(format!(
            "{}:{}:{}",
            info.dwVolumeSerialNumber, info.nFileIndexHigh, info.nFileIndexLow
        ))
    }
    #[cfg(not(any(unix, windows)))]
    {
        Err("unsupported_platform".into())
    }
}
fn root(v: &Value) -> Result<PathBuf, String> {
    let path = PathBuf::from(v["root"].as_str().ok_or("workspace-root")?);
    let canonical = io(fs::canonicalize(&path))?;
    if display(&canonical)? != display(&path)?
        || identity(&canonical)? != v["identity"].as_str().ok_or("workspace-changed")?
    {
        return Err("workspace-changed".into());
    }
    Ok(canonical)
}

fn protected(part: &str) -> bool {
    #[cfg(windows)]
    {
        let part = part.to_ascii_lowercase();
        part == ".git" || part.starts_with(".zaskia-tmp-")
    }
    #[cfg(not(windows))]
    {
        part == ".git" || part.starts_with(".zaskia-tmp-")
    }
}
fn resolve(v: &Value, relative: &str, creating: bool) -> Result<PathBuf, String> {
    if relative.contains('\0') || relative.contains('\\') {
        return Err("workspace-path".into());
    }
    #[cfg(windows)]
    if relative.contains(':') {
        return Err("workspace-path".into());
    }
    let base = root(v)?;
    let mut parts = Vec::new();
    for part in Path::new(relative).components() {
        match part {
            Component::Normal(part) => {
                parts.push(part.to_str().ok_or("workspace-path")?.to_string())
            }
            Component::CurDir => {}
            Component::ParentDir => {
                if parts.pop().is_none() {
                    return Err("workspace-escape".into());
                }
            }
            _ => return Err("workspace-path".into()),
        }
    }
    if parts.iter().any(|s| protected(s)) {
        return Err("workspace-protected".into());
    }
    let mut path = base;
    for part in parts {
        path.push(part);
        match fs::symlink_metadata(&path) {
            Ok(meta) => {
                if linked(&meta) {
                    return Err("workspace-link".into());
                }
                if display(&io(fs::canonicalize(&path))?)? != display(&path)? {
                    return Err("workspace-changed".into());
                }
            }
            Err(e) if e.kind() == std::io::ErrorKind::NotFound && creating => {}
            Err(e) => return io::<()>(Err(e)).map(|_| path),
        }
    }
    Ok(path)
}
pub(crate) fn display(path: &Path) -> Result<String, String> {
    let text = path.to_str().ok_or("workspace-path")?;
    #[cfg(windows)]
    {
        if let Some(tail) = text.strip_prefix(r"\\?\UNC\") {
            return Ok(format!(r"\\{tail}"));
        }
        if let Some(tail) = text.strip_prefix(r"\\?\") {
            return Ok(tail.to_string());
        }
    }
    Ok(text.to_string())
}
fn relative(base: &Path, path: &Path) -> Result<String, String> {
    let result = display(path.strip_prefix(base).map_err(|_| "workspace-escape")?)?;
    #[cfg(windows)]
    {
        Ok(result.replace('\\', "/"))
    }
    #[cfg(not(windows))]
    {
        Ok(result)
    }
}
fn read(path: &Path) -> Result<Vec<u8>, String> {
    read_limited(path, LIMIT)
}
fn read_limited(path: &Path, limit: usize) -> Result<Vec<u8>, String> {
    let before = io(fs::symlink_metadata(path))?;
    if !before.is_file() || linked(&before) {
        return Err("workspace-link".into());
    }
    let mut options = OpenOptions::new();
    options.read(true);
    #[cfg(unix)]
    {
        use std::os::unix::fs::OpenOptionsExt;
        options.custom_flags(libc::O_NOFOLLOW | libc::O_NONBLOCK);
    }
    #[cfg(windows)]
    {
        use std::os::windows::fs::OpenOptionsExt;
        options.custom_flags(0x00200000);
    }
    let file = io(options.open(path))?;
    let meta = io(file.metadata())?;
    if !meta.is_file() || linked(&meta) {
        return Err("workspace-link".into());
    }
    if meta.len() > limit as u64 {
        return Err("file-too-large".into());
    }
    let stamp = crate::app_files::version(&file)?;
    let mut bytes = Vec::new();
    io((&file).take((limit + 1) as u64).read_to_end(&mut bytes))?;
    if bytes.len() > limit {
        return Err("file-too-large".into());
    }
    if crate::app_files::version(&file)? != stamp {
        return Err("workspace-changed".into());
    }
    Ok(bytes)
}
fn hash(bytes: &[u8]) -> String {
    format!("{:x}", Sha256::digest(bytes))
}
fn utf16_byte(text: &str, units: usize) -> (usize, usize) {
    let mut n = 0;
    for (index, c) in text.char_indices() {
        if n + c.len_utf16() > units {
            return (index, n);
        }
        n += c.len_utf16();
    }
    (text.len(), n)
}
struct State {
    done: bool,
    result: Value,
    error: Option<String>,
}
struct Job {
    cancelled: AtomicBool,
    state: Mutex<State>,
}
impl Job {
    fn check(&self) -> Result<(), String> {
        if self.cancelled.load(Ordering::Acquire) {
            Err("workspace-cancelled".into())
        } else {
            Ok(())
        }
    }
    fn finish(&self, result: Result<Value, String>) {
        let mut state = self.state.lock().unwrap_or_else(|e| e.into_inner());
        match result {
            Ok(value) => state.result = value,
            Err(error) => state.error = Some(error),
        }
        state.done = true;
    }
}
// Serialize writers to the same directory within this process, including two
// overlapping user-selected roots. Never wait on a cancelled previous writer.
pub(crate) struct WriteGuard(String);
impl WriteGuard {
    pub(crate) fn acquire(parent: &Path) -> Result<Self, String> {
        let key = identity(parent)?;
        let mut active = WRITES
            .get_or_init(Default::default)
            .lock()
            .map_err(|_| "workspace-state")?;
        if !active.insert(key.clone()) {
            return Err("file-conflict".into());
        }
        Ok(Self(key))
    }
}
impl Drop for WriteGuard {
    fn drop(&mut self) {
        if let Some(active) = WRITES.get() {
            active
                .lock()
                .unwrap_or_else(|e| e.into_inner())
                .remove(&self.0);
        }
    }
}
struct Scratch(PathBuf);
impl Drop for Scratch {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.0);
    }
}
fn create_file(path: &Path, bytes: &[u8]) -> Result<(), String> {
    let mut options = OpenOptions::new();
    options.write(true).create_new(true);
    #[cfg(unix)]
    {
        use std::os::unix::fs::OpenOptionsExt;
        options.mode(0o600);
    }
    let mut file = io(options.open(path))?;
    io(file.write_all(bytes))?;
    io(file.sync_all())
}
fn run(job: &Job, v: &Value) -> Result<Value, String> {
    job.check()?;
    let base = root(v)?;
    let args = &v["arguments"];
    let path_arg = || {
        args["path"]
            .as_str()
            .ok_or_else(|| "workspace-path".to_string())
    };
    match v["operation"].as_str() {
        Some("files.list") => {
            let path = resolve(v, args["path"].as_str().unwrap_or(""), false)?;
            let mut entries = Vec::new();
            let mut truncated = false;
            for entry in io(fs::read_dir(path))? {
                job.check()?;
                if entries.len() >= 100 {
                    truncated = true;
                    break;
                }
                let entry = io(entry)?;
                let meta = io(fs::symlink_metadata(entry.path()))?;
                if linked(&meta) || protected(&entry.file_name().to_string_lossy()) {
                    continue;
                }
                entries.push(json!({"path":relative(&base,&entry.path())?,"kind":if meta.is_dir(){"directory"}else{"file"}}));
            }
            entries.sort_by(|a, b| {
                a["path"]
                    .as_str()
                    .unwrap_or("")
                    .encode_utf16()
                    .cmp(b["path"].as_str().unwrap_or("").encode_utf16())
            });
            Ok(json!({"entries":entries,"truncated":truncated}))
        }
        Some("files.read") => {
            let relative = path_arg()?;
            let bytes = read(&resolve(v, relative, false)?)?;
            job.check()?;
            let text = String::from_utf8_lossy(&bytes);
            let count = text.encode_utf16().count();
            let offset = match args.get("offset") {
                None => 0,
                Some(v) => v
                    .as_u64()
                    .filter(|n| *n <= 1000000)
                    .ok_or("workspace-path")? as usize,
            };
            let (start, start_units) = utf16_byte(&text, offset.min(count));
            let (end, used) = utf16_byte(&text[start..], 4000);
            let next = start_units + used;
            Ok(
                json!({"path":relative,"sha256":hash(&bytes),"totalChars":count,"nextOffset":if next<count{json!(next)}else{Value::Null},"text":&text[start..start+end]}),
            )
        }
        Some("files.mkdir") => {
            let relative = path_arg()?;
            let path = resolve(v, relative, true)?;
            job.check()?;
            root(v)?;
            match fs::create_dir(&path) {
                Ok(()) => {}
                Err(e) if e.kind() == std::io::ErrorKind::AlreadyExists && path.is_dir() => {}
                Err(e) => return io::<()>(Err(e)).map(|_| Value::Null),
            }
            Ok(json!({"path":relative,"verified":path.is_dir()}))
        }
        Some("files.write") => {
            let relative = path_arg()?;
            let path = resolve(v, relative, true)?;
            if path == base {
                return Err("workspace-path".into());
            }
            let _write = WriteGuard::acquire(path.parent().ok_or("workspace-path")?)?;
            let content = args["content"].as_str().ok_or("workspace-path")?;
            if content.len() > LIMIT || content.encode_utf16().count() > 32768 {
                return Err("file-too-large".into());
            }
            let original = match fs::symlink_metadata(&path) {
                Ok(_) => Some(read(&path)?),
                Err(e) if e.kind() == std::io::ErrorKind::NotFound => None,
                Err(e) => return io::<()>(Err(e)).map(|_| Value::Null),
            };
            let before = original.as_ref().map(|bytes| hash(bytes));
            if let Some(before) = &before {
                if args["expectedSha256"].as_str() != Some(before) {
                    return Err("file-conflict-read-first".into());
                }
            } else if !args["expectedSha256"].is_null() {
                return Err("file-create-omit-hash".into());
            }
            if let Some(original) = &original {
                job.check()?;
                let backups = Path::new(v["backups"].as_str().ok_or("workspace-io")?);
                io(fs::create_dir_all(backups))?;
                let saved = backups.join(before.as_ref().ok_or("workspace-io")?);
                if saved.exists() {
                    if hash(&read(&saved)?) != before.as_deref().ok_or("workspace-io")? {
                        return Err("workspace-io".into());
                    }
                } else {
                    create_file(&saved, original)?;
                }
            }
            let parent = path.parent().ok_or("workspace-path")?;
            let temporary = parent.join(format!(".zaskia-tmp-{}", token()?));
            let builder = fs::DirBuilder::new();
            #[cfg(unix)]
            let builder = {
                use std::os::unix::fs::DirBuilderExt;
                let mut builder = builder;
                builder.mode(0o700);
                builder
            };
            io(builder.create(&temporary))?;
            let scratch = Scratch(temporary);
            let staged = scratch.0.join("content");
            create_file(&staged, content.as_bytes())?;
            job.check()?;
            let target = resolve(v, relative, true)?;
            let now = match fs::symlink_metadata(&target) {
                Ok(_) => Some(hash(&read(&target)?)),
                Err(e) if e.kind() == std::io::ErrorKind::NotFound => None,
                Err(e) => return io::<()>(Err(e)).map(|_| Value::Null),
            };
            if now != before {
                return Err("file-conflict".into());
            }
            job.check()?;
            io(fs::rename(&staged, &target))?;
            let after = hash(&read(&target)?);
            if after != hash(content.as_bytes()) {
                return Err("file-verification".into());
            }
            let mut result =
                json!({"verified":true,"path":relative,"bytes":content.len(),"sha256":after});
            if let Some(before) = before {
                result["backup"] = json!(before);
            }
            Ok(result)
        }
        Some("files.search") => {
            let query = args["query"]
                .as_str()
                .filter(|s| !s.is_empty())
                .ok_or("search-empty")?
                .to_lowercase();
            let mut folders = VecDeque::from([String::new()]);
            let mut scanned = 0;
            let mut visited = 0;
            let mut matches = Vec::new();
            while let Some(folder) = folders.pop_front() {
                if scanned >= 200 || matches.len() >= 40 || visited >= 20000 {
                    break;
                }
                for entry in io(fs::read_dir(resolve(v, &folder, false)?))? {
                    job.check()?;
                    visited += 1;
                    if visited > 20000 {
                        break;
                    }
                    let entry = io(entry)?;
                    let rel = relative(&base, &entry.path())?;
                    if rel.split('/').any(|part| part.starts_with('.')) {
                        continue;
                    }
                    let meta = io(fs::symlink_metadata(entry.path()))?;
                    if linked(&meta) {
                        continue;
                    }
                    if meta.is_dir() && rel.split('/').count() < 4 {
                        if folders.len() < 100 {
                            folders.push_back(rel);
                        }
                        continue;
                    }
                    if !meta.is_file() || scanned >= 200 {
                        continue;
                    }
                    scanned += 1;
                    if meta.len() > LIMIT as u64 {
                        continue;
                    }
                    let bytes = read(&resolve(v, &rel, false)?)?;
                    let text = String::from_utf8_lossy(&bytes);
                    for (index, line) in text.split('\n').enumerate() {
                        if matches.len() >= 40 {
                            break;
                        }
                        if line.to_lowercase().contains(&query) {
                            let (end, _) = utf16_byte(line, 200);
                            matches.push(json!({"path":rel,"line":index+1,"text":&line[..end]}));
                        }
                    }
                    if matches.len() >= 40 {
                        break;
                    }
                }
            }
            Ok(json!({"matches":matches,"scanned":scanned,"bounded":true}))
        }
        _ => Err("unknown_operation".into()),
    }
}
pub fn dispatch(v: &Value) -> Result<Value, String> {
    match v["op"].as_str() {
        Some("workspace.open") => {
            let path = io(fs::canonicalize(
                v["path"].as_str().ok_or("workspace-root")?,
            ))?;
            if path.parent().is_none() {
                return Err("workspace-root".into());
            }
            Ok(json!({"root":display(&path)?,"identity":identity(&path)?}))
        }
        Some("workspace.view") => {
            use base64::{engine::general_purpose::STANDARD, Engine};
            let relative = v["path"].as_str().ok_or("workspace-path")?;
            let path = resolve(v, relative, false)?;
            let text = v["text"] == true;
            let bytes = read_limited(&path, if text { LIMIT } else { 16 * 1024 * 1024 })?;
            if resolve(v, relative, false)? != path {
                return Err("workspace-changed".into());
            }
            let name = path
                .file_name()
                .and_then(|s| s.to_str())
                .ok_or("workspace-path")?;
            if text {
                Ok(json!({"name":name,"text":String::from_utf8(bytes).map_err(|_|"file-utf8")?}))
            } else {
                Ok(json!({"name":name,"bytes":STANDARD.encode(bytes)}))
            }
        }
        Some("workspace.resolve") => Ok(json!(display(&resolve(
            v,
            v["path"].as_str().ok_or("workspace-path")?,
            v["creating"] == true
        )?)?)),
        Some("workspace.start") => {
            if !matches!(
                v["operation"].as_str(),
                Some("files.list" | "files.read" | "files.write" | "files.mkdir" | "files.search")
            ) {
                return Err("unknown_operation".into());
            }
            let id = token()?;
            let job = Arc::new(Job {
                cancelled: AtomicBool::new(false),
                state: Mutex::new(State {
                    done: false,
                    result: Value::Null,
                    error: None,
                }),
            });
            let mut registry = jobs().lock().map_err(|_| "workspace-state")?;
            if registry.len() >= 16 {
                return Err("workspace-busy".into());
            }
            if registry.contains_key(&id) {
                return Err("workspace-random".into());
            }
            registry.insert(id.clone(), job.clone());
            drop(registry);
            let input = v.clone();
            if std::thread::Builder::new()
                .name("zaskia-workspace".into())
                .spawn(move || {
                    let result = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
                        run(&job, &input)
                    }))
                    .unwrap_or_else(|_| Err("workspace-worker".into()));
                    job.finish(result);
                })
                .is_err()
            {
                jobs().lock().map_err(|_| "workspace-state")?.remove(&id);
                return Err("workspace-worker".into());
            }
            Ok(json!({"id":id}))
        }
        Some(op @ ("workspace.poll" | "workspace.cancel" | "workspace.release")) => {
            let id = v["id"].as_str().ok_or("workspace-state")?;
            let mut registry = jobs().lock().map_err(|_| "workspace-state")?;
            let job = registry.get(id).ok_or("workspace-state")?.clone();
            if op == "workspace.cancel" {
                job.cancelled.store(true, Ordering::Release);
                return Ok(Value::Null);
            }
            let state = job.state.lock().map_err(|_| "workspace-state")?;
            if op == "workspace.release" {
                if !state.done {
                    return Err("workspace-busy".into());
                }
                registry.remove(id);
                return Ok(Value::Null);
            }
            Ok(json!({"done":state.done,"result":state.result,"error":state.error}))
        }
        _ => Err("unknown_operation".into()),
    }
}
