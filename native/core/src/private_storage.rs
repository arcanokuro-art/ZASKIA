//! Disposable model metadata and download queue records. Never agent tools.
use crate::{persistence, records};
use serde_json::{json, Value};
use std::{
    collections::HashSet,
    fs,
    path::Path,
    sync::{Mutex, OnceLock},
    time::UNIX_EPOCH,
};
const LIMIT: usize = 8 * 1024 * 1024;
static QUEUES: OnceLock<Mutex<()>> = OnceLock::new();
fn model(v: &Value) -> Result<(), String> {
    for key in ["path", "format", "capabilities", "engine"] {
        if !v[key].is_string() {
            return Err("catalog_schema".into());
        }
    }
    if v["bytes"].as_u64().is_none()
        || v["mtime"].as_i64().is_none()
        || v["metadata"]
            .as_object()
            .is_none_or(|m| m.values().any(|v| !v.is_string()))
    {
        return Err("catalog_schema".into());
    }
    Ok(())
}
fn catalog(v: &Value) -> Result<Value, String> {
    if v["version"] != 1 || !v["scope"].is_string() {
        return Err("catalog_version".into());
    }
    let entries = v["entries"].as_object().ok_or("catalog_schema")?;
    if entries.len() > 20_000 {
        return Err("catalog_count_limit".into());
    }
    for value in entries.values() {
        model(value)?;
    }
    Ok(v.clone())
}
fn component(s: &str) -> bool {
    if s.is_empty()
        || s == "."
        || s == ".."
        || s.len() > 255
        || s.ends_with([' ', '.'])
        || s.chars()
            .any(|c| c.is_control() || "\\/:<>\"|?*".contains(c))
    {
        return false;
    }
    let base = s.split('.').next().unwrap_or("").to_ascii_uppercase();
    !matches!(base.as_str(), "CON" | "PRN" | "AUX" | "NUL")
        && !((base.starts_with("COM") || base.starts_with("LPT"))
            && base.len() == 4
            && matches!(base.as_bytes()[3], b'1'..=b'9'))
}
pub fn download(v: &Value) -> Result<Value, String> {
    let repo = v["repo"].as_str().ok_or("download_repo")?;
    if repo.split('/').count() != 2
        || repo.split('/').any(|p| {
            !component(p)
                || !p
                    .bytes()
                    .all(|c| c.is_ascii_alphanumeric() || b"_.-".contains(&c))
        })
    {
        return Err("download_repo".into());
    }
    let revision = v["revision"].as_str().ok_or("download_revision")?;
    if revision.len() != 40 || !revision.bytes().all(|b| b.is_ascii_hexdigit()) {
        return Err("download_revision".into());
    }
    let metadata = v["metadata"].as_object().ok_or("download_metadata")?;
    if !v["metadata"]["lfs"].is_null() && !v["metadata"]["lfs"].is_object() {
        return Err("download_metadata".into());
    }
    let name = metadata
        .get("rfilename")
        .and_then(Value::as_str)
        .ok_or("download_filename")?;
    if name.split('/').any(|p| !component(p)) {
        return Err("download_filename".into());
    }
    for value in [&v["metadata"]["size"], &v["metadata"]["lfs"]["size"]] {
        if !value.is_null() && value.as_u64().is_none_or(|n| n > i64::MAX as u64) {
            return Err("download_size".into());
        }
    }
    if let Some(hash) = v["metadata"]["lfs"]["sha256"].as_str() {
        if hash.len() != 64 || !hash.bytes().all(|c| c.is_ascii_hexdigit()) {
            return Err("download_hash".into());
        }
    }
    if !v["metadata"]["lfs"]["sha256"].is_null() && !v["metadata"]["lfs"]["sha256"].is_string() {
        return Err("download_hash".into());
    }
    let mut out = v.clone();
    for (key, default) in [("destination", ""), ("status", "En cola"), ("error", "")] {
        if out[key].is_null() {
            out[key] = json!(default);
        } else if !out[key].is_string() {
            return Err("download_schema".into());
        }
    }
    if out["finished"].is_null() {
        out["finished"] = json!(false);
    } else if !out["finished"].is_boolean() {
        return Err("download_schema".into());
    }
    if out["received"].is_null() {
        out["received"] = json!(0);
    } else if out["received"].as_i64().is_none_or(|n| n < 0) {
        return Err("download_size".into());
    }
    if !out["total"].is_null() && out["total"].as_i64().is_none_or(|n| n < 0) {
        return Err("download_size".into());
    }
    Ok(out)
}
pub fn dispatch(v: &Value) -> Result<Value, String> {
    match v["op"].as_str().ok_or("missing_op")? {
        "catalog.read" => {
            let p = Path::new(v["path"].as_str().ok_or("missing_path")?);
            let Some(data) = persistence::read_limited(p, LIMIT as u64)? else {
                return Ok(json!({"entries":{}}));
            };
            if data["version"] != 1 || data["scope"] != v["scope"] {
                return Ok(json!({"entries":{}}));
            }
            catalog(&data)
        }
        "catalog.save" => {
            let data = catalog(&v["catalog"])?;
            persistence::write_limited(
                Path::new(v["path"].as_str().ok_or("missing_path")?),
                &data,
                LIMIT,
            )?;
            Ok(json!(true))
        }
        "catalog.probe" => {
            let files = v["files"]
                .as_array()
                .filter(|f| f.len() <= 20_000)
                .ok_or("catalog_count_limit")?;
            let entries = v["entries"].as_object().ok_or("catalog_schema")?;
            let mut seen = HashSet::new();
            let mut candidates = Vec::new();
            for source in files {
                let path = Path::new(source.as_str().ok_or("catalog_path")?);
                let Ok(meta) = fs::symlink_metadata(path) else {
                    continue;
                };
                if !meta.is_file() || meta.file_type().is_symlink() {
                    continue;
                }
                let Ok(canonical) = fs::canonicalize(path) else {
                    continue;
                };
                let key = records::display(&canonical)?;
                let gguf = canonical
                    .extension()
                    .and_then(|s| s.to_str())
                    .is_some_and(|s| s.eq_ignore_ascii_case("gguf"));
                let package = canonical
                    .parent()
                    .filter(|p| !gguf && p.join("config.json").is_file());
                let identity = package.unwrap_or(&canonical).to_path_buf();
                if !seen.insert(identity) {
                    continue;
                }
                let stamp = meta
                    .modified()
                    .ok()
                    .and_then(|s| s.duration_since(UNIX_EPOCH).ok())
                    .map(|d| d.as_micros() as i64)
                    .unwrap_or(-1);
                let prior = entries
                    .get(&key)
                    .or_else(|| entries.get(source.as_str().unwrap()));
                // Packages are reinspected once per root: a different shard/config can change independently.
                let cached = prior
                    .filter(|p| {
                        gguf && stamp >= 0
                            && model(p).is_ok()
                            && p["mtime"].as_i64() == Some(stamp)
                            && p["bytes"].as_u64() == Some(meta.len())
                    })
                    .cloned();
                candidates.push(json!({"source":source,"key":key,"mtime":stamp,"sourceBytes":meta.len(),"cached":cached}));
            }
            Ok(json!(candidates))
        }
        "downloads.validate" => download(&v["download"]),
        "downloads.read" => {
            let _guard = QUEUES
                .get_or_init(|| Mutex::new(()))
                .lock()
                .map_err(|_| "download_lock_failed")?;
            let data = persistence::read_limited(
                Path::new(v["path"].as_str().ok_or("missing_path")?),
                LIMIT as u64,
            )?
            .unwrap_or(json!([]));
            let rows = data
                .as_array()
                .filter(|a| a.len() <= 2000)
                .ok_or("download_count_limit")?;
            let mut items = Vec::new();
            let mut unreadable = Vec::new();
            for (i, row) in rows.iter().enumerate() {
                match download(row) {
                    Ok(mut item) => {
                        if item["finished"] != true {
                            item["status"] = json!("Pausada");
                        }
                        items.push(item);
                    }
                    Err(code) => unreadable.push(json!({"index":i,"code":code})),
                }
            }
            Ok(json!({"items":items,"unreadable":unreadable}))
        }
        "downloads.save" => {
            let rows = v["items"]
                .as_array()
                .filter(|a| a.len() <= 2000)
                .ok_or("download_count_limit")?;
            let mut data = rows.iter().map(download).collect::<Result<Vec<_>, _>>()?;
            let _guard = QUEUES
                .get_or_init(|| Mutex::new(()))
                .lock()
                .map_err(|_| "download_lock_failed")?;
            let path = Path::new(v["path"].as_str().ok_or("missing_path")?);
            // Preserve rejected legacy records instead of silently overwriting them on the next save.
            if let Some(old) = persistence::read_limited(path, LIMIT as u64)? {
                for row in old.as_array().ok_or("download_schema")? {
                    if download(row).is_err() {
                        data.push(row.clone());
                    }
                }
            }
            if data.len() > 2000 {
                return Err("download_count_limit".into());
            }
            persistence::write_limited(path, &json!(data), LIMIT)?;
            Ok(json!(true))
        }
        _ => Err("unknown_private_storage_operation".into()),
    }
}
