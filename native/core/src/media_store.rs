//! App-owned gallery metadata. This service never invokes a generative model.
use serde_json::{json, Value};
use std::{
    fs,
    path::{Path, PathBuf},
    sync::{Mutex, OnceLock},
    time::{SystemTime, UNIX_EPOCH},
};
static ACCESS: OnceLock<Mutex<()>> = OnceLock::new();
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
fn directory(path: &Path, create: bool) -> Result<PathBuf, String> {
    if create {
        fs::create_dir_all(path).map_err(|_| "media_directory")?;
    }
    let meta = fs::symlink_metadata(path).map_err(|_| "media_directory")?;
    if !meta.is_dir() || linked(&meta) {
        return Err("media_directory".into());
    }
    fs::canonicalize(path).map_err(|_| "media_directory".into())
}
fn validate(value: &Value) -> Result<Value, String> {
    if !value.is_object()
        || !value["kind"].is_string()
        || !value["prompt"].is_string()
        || value["created"].as_i64().is_none()
        || !value["status"].is_string()
        || value["files"]
            .as_array()
            .is_none_or(|files| files.iter().any(|f| !f.is_string()))
    {
        return Err("media_record".into());
    }
    Ok(value.clone())
}
fn read(path: &Path) -> Result<Value, String> {
    let path = directory(path, false)?.join("job.json");
    validate(&crate::persistence::read(&path)?.ok_or("media_missing")?)
}
pub fn dispatch(v: &Value) -> Result<Value, String> {
    let _guard = ACCESS
        .get_or_init(|| Mutex::new(()))
        .lock()
        .map_err(|_| "media_lock")?;
    let path = Path::new(
        v["path"]
            .as_str()
            .filter(|s| !s.is_empty())
            .ok_or("media_path")?,
    );
    match v["op"].as_str() {
        Some("mediaStore.root") => Ok(json!(crate::workspace::display(&directory(path, true)?)?)),
        Some("mediaStore.create") => {
            let root = directory(path, true)?;
            let mut random = [0u8; 16];
            getrandom::getrandom(&mut random).map_err(|_| "media_random")?;
            let job = root.join(format!("job-{:032x}", u128::from_be_bytes(random)));
            let builder = fs::DirBuilder::new();
            #[cfg(unix)]
            let builder = {
                use std::os::unix::fs::DirBuilderExt;
                let mut builder = builder;
                builder.mode(0o700);
                builder
            };
            builder.create(&job).map_err(|_| "media_directory")?;
            let result = (|| {
                let created = SystemTime::now()
                    .duration_since(UNIX_EPOCH)
                    .map_err(|_| "media_time")?
                    .as_millis()
                    .min(i64::MAX as u128) as i64;
                let data = validate(
                    &json!({"kind":v["kind"],"prompt":v["prompt"],"created":created,"status":"Procesando en el motor","files":[]}),
                )?;
                crate::persistence::write(&job.join("job.json"), &data)?;
                Ok(json!(crate::workspace::display(&job)?))
            })();
            if result.is_err() {
                let _ = fs::remove_dir_all(&job);
            }
            result
        }
        Some("mediaStore.record") => {
            let job = directory(path, false)?;
            crate::persistence::write(&job.join("job.json"), &validate(&v["data"])?)
        }
        Some("mediaStore.read") => read(path),
        Some("mediaStore.list") => {
            let root = directory(path, true)?;
            let mut results = Vec::new();
            for (index, entry) in fs::read_dir(root)
                .map_err(|_| "media_directory")?
                .enumerate()
            {
                if index >= 20000 {
                    return Err("media_count_limit".into());
                }
                let entry = entry.map_err(|_| "media_directory")?;
                let meta = fs::symlink_metadata(entry.path()).map_err(|_| "media_directory")?;
                if !meta.is_dir() || linked(&meta) {
                    continue;
                }
                if let Ok(mut data) = read(&entry.path()) {
                    data["directory"] = json!(crate::workspace::display(&entry.path())?);
                    results.push(data);
                }
            }
            results.sort_by_key(|v| std::cmp::Reverse(v["created"].as_i64().unwrap_or(0)));
            Ok(json!(results))
        }
        _ => Err("unknown_operation".into()),
    }
}
