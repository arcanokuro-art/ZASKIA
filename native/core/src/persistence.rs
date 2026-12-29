//! Private application records. Not registered as agent tools or permissions.
use serde_json::Value;
use std::{
    fs::{self, File, OpenOptions},
    io::{Read, Write},
    path::Path,
    sync::{Mutex, OnceLock},
};
static WRITES: OnceLock<Mutex<()>> = OnceLock::new();
pub fn read(path: &Path) -> Result<Option<Value>, String> {
    read_limited(path, 4_000_000)
}
pub fn read_limited(path: &Path, limit: u64) -> Result<Option<Value>, String> {
    let meta = match fs::symlink_metadata(path) {
        Ok(m) => m,
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => return Ok(None),
        Err(_) => return Err("record_unreadable".into()),
    };
    if !meta.is_file() || meta.file_type().is_symlink() {
        return Err("record_not_regular".into());
    }
    if meta.len() > limit {
        return Err("record_size_limit".into());
    }
    let mut bytes = Vec::new();
    File::open(path)
        .map_err(|_| "record_unreadable")?
        .take(limit + 1)
        .read_to_end(&mut bytes)
        .map_err(|_| "record_unreadable")?;
    if bytes.len() as u64 > limit {
        return Err("record_size_limit".into());
    }
    serde_json::from_slice(&bytes)
        .map(Some)
        .map_err(|_| "record_invalid_json".into())
}
pub fn write(path: &Path, value: &Value) -> Result<Value, String> {
    write_limited(path, value, 4_000_000)
}
pub fn write_limited(path: &Path, value: &Value, limit: usize) -> Result<Value, String> {
    let data = serde_json::to_vec(value).map_err(|_| "record_invalid_json")?;
    write_bytes(path, &data, limit)?;
    Ok(value.clone())
}
/// Internal atomic text/binary output; never dispatched as a general agent tool.
pub fn write_bytes(path: &Path, data: &[u8], limit: usize) -> Result<(), String> {
    let _guard = WRITES
        .get_or_init(|| Mutex::new(()))
        .lock()
        .map_err(|_| "record_lock_failed")?;
    if data.len() > limit {
        return Err("record_size_limit".into());
    }
    let parent = path
        .parent()
        .filter(|p| !p.as_os_str().is_empty())
        .unwrap_or(Path::new("."));
    fs::create_dir_all(parent).map_err(|_| "record_directory_failed")?;
    if let Ok(meta) = fs::symlink_metadata(path) {
        if !meta.is_file() || meta.file_type().is_symlink() {
            return Err("record_not_regular".into());
        }
    }
    let root = fs::canonicalize(parent).map_err(|_| "record_directory_failed")?;
    let name = path.file_name().ok_or("invalid_record_path")?;
    let target = root.join(name);
    let mut random = [0u8; 16];
    getrandom::getrandom(&mut random).map_err(|_| "secure_random_unavailable")?;
    let hex = b"0123456789abcdef";
    let token: String = random
        .iter()
        .flat_map(|b| {
            [
                hex[(b >> 4) as usize] as char,
                hex[(b & 15) as usize] as char,
            ]
        })
        .collect();
    let temp = root.join(format!(".zaskia-record-{token}.tmp"));
    let mut created = false;
    let result = (|| {
        let mut options = OpenOptions::new();
        options.write(true).create_new(true);
        #[cfg(unix)]
        {
            use std::os::unix::fs::OpenOptionsExt;
            options.mode(0o600);
        }
        let mut file = options.open(&temp).map_err(|_| "record_create_failed")?;
        created = true;
        file.write_all(data)
            .and_then(|_| file.sync_all())
            .map_err(|_| "record_write_failed")?;
        drop(file);
        fs::rename(&temp, &target).map_err(|_| "record_commit_failed")?;
        #[cfg(unix)]
        {
            if let Ok(dir) = File::open(&root) {
                let _ = dir.sync_all();
            }
        }
        Ok(())
    })();
    if created && result.is_err() {
        let _ = fs::remove_file(&temp);
    }
    result
}
