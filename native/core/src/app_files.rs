//! Trusted UI file-picker I/O, separate from agent workspace tools and grants.
use base64::{engine::general_purpose::STANDARD, Engine};
use serde_json::{json, Value};
use std::{fs, io::Read, path::Path};
const MAX: usize = 16 * 1024 * 1024;
pub(crate) fn version(file: &std::fs::File) -> Result<Value, String> {
    let mut stamp = crate::download_transport::file_stamp(file)?;
    let time = file
        .metadata()
        .and_then(|m| m.modified())
        .map_err(|_| "app_file_read")?;
    let (sign, nanos) = match time.duration_since(std::time::UNIX_EPOCH) {
        Ok(t) => ("", t.as_nanos()),
        Err(e) => ("-", e.duration().as_nanos()),
    };
    stamp["closedFileModified"] = json!(format!("{sign}{nanos}"));
    Ok(stamp)
}
pub(crate) fn read(path: &Path, limit: usize) -> Result<Vec<u8>, String> {
    if limit > MAX {
        return Err("app_file_limit".into());
    }
    let path = fs::canonicalize(path).map_err(|_| "app_file_missing")?;
    let file = crate::download_transport::open_file(&path, false, false)?;
    let before = version(&file)?;
    if before["bytes"].as_u64().ok_or("app_file_invalid")? > limit as u64 {
        return Err("app_file_limit".into());
    }
    let mut bytes = Vec::new();
    (&file)
        .take(limit as u64 + 1)
        .read_to_end(&mut bytes)
        .map_err(|_| "app_file_read")?;
    if bytes.len() > limit {
        return Err("app_file_limit".into());
    }
    if version(&file)? != before {
        return Err("app_file_changed".into());
    }
    Ok(bytes)
}
pub(crate) fn text(path: &Path, limit: usize) -> Result<String, String> {
    String::from_utf8(read(path, limit)?).map_err(|_| "app_file_utf8".into())
}
pub fn dispatch(v: &Value) -> Result<Value, String> {
    let path = Path::new(
        v["path"]
            .as_str()
            .filter(|s| !s.is_empty())
            .ok_or("app_file_path")?,
    );
    match v["op"].as_str() {
        Some("appFiles.directory") => {
            fs::create_dir_all(path).map_err(|_| "app_file_directory")?;
            crate::workspace::identity(path)?;
            Ok(json!(crate::workspace::display(
                &fs::canonicalize(path).map_err(|_| "app_file_directory")?
            )?))
        }
        Some("appFiles.length") => {
            let path = fs::canonicalize(path).map_err(|_| "app_file_missing")?;
            let file = crate::download_transport::open_file(&path, false, false)?;
            Ok(json!(file.metadata().map_err(|_| "app_file_read")?.len()))
        }
        Some("appFiles.checkDirectory") => {
            let parent = fs::canonicalize(path).map_err(|_| "app_file_directory")?;
            crate::workspace::identity(&parent)?;
            let mut random = [0u8; 16];
            getrandom::getrandom(&mut random).map_err(|_| "app_file_random")?;
            let probe = parent.join(format!(
                ".zaskia-check-{:032x}",
                u128::from_be_bytes(random)
            ));
            fs::create_dir(&probe).map_err(|_| "app_file_directory")?;
            fs::remove_dir(probe).map_err(|_| "app_file_directory")?;
            Ok(json!(true))
        }
        Some("appFiles.readText") => Ok(json!(text(
            path,
            v["limit"]
                .as_u64()
                .filter(|n| *n <= MAX as u64)
                .ok_or("app_file_limit")? as usize
        )?)),
        Some("appFiles.readBytes") => Ok(json!(STANDARD.encode(read(path, MAX)?))),
        Some("appFiles.writeText") => {
            let data = v["text"].as_str().ok_or("app_file_text")?;
            crate::persistence::write_bytes(path, data.as_bytes(), MAX)?;
            Ok(json!(true))
        }
        Some("appFiles.writeBytes") => {
            let encoded = v["bytes"]
                .as_str()
                .filter(|s| s.len() <= MAX * 2)
                .ok_or("app_file_limit")?;
            let bytes = STANDARD.decode(encoded).map_err(|_| "app_file_bytes")?;
            crate::persistence::write_bytes(path, &bytes, MAX)?;
            Ok(json!(true))
        }
        Some("appFiles.exists") => Ok(json!(fs::metadata(path)
            .map(|m| m.is_file())
            .unwrap_or(false))),
        _ => Err("unknown_operation".into()),
    }
}
