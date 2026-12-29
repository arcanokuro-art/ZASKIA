//! Small app-owned reports/logs. No prompt or generated text is added to logs.
use crate::{measurements, persistence};
use serde_json::{json, Value};
use std::{
    fs,
    io::{Read, Seek, SeekFrom},
    path::Path,
    sync::{Mutex, OnceLock},
};
static ACCESS: OnceLock<Mutex<()>> = OnceLock::new();
fn list(path: &Path) -> Result<Vec<Value>, String> {
    let data = persistence::read(path)?.unwrap_or_else(|| json!([]));
    data.as_array()
        .ok_or("benchmark_invalid")?
        .iter()
        .map(measurements::validate)
        .collect()
}
fn log(path: &Path) -> Result<String, String> {
    match fs::symlink_metadata(path) {
        Ok(_) => {}
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => return Ok(String::new()),
        Err(_) => return Err("diagnostics_io".into()),
    }
    let mut file = crate::download_transport::open_file(path, false, false)?;
    let len = file.metadata().map_err(|_| "diagnostics_io")?.len();
    if len > 100000 {
        file.seek(SeekFrom::End(-100000))
            .map_err(|_| "diagnostics_io")?;
    }
    let mut bytes = Vec::new();
    file.take(100000)
        .read_to_end(&mut bytes)
        .map_err(|_| "diagnostics_io")?;
    Ok(String::from_utf8_lossy(&bytes).to_string())
}
pub fn dispatch(v: &Value) -> Result<Value, String> {
    let _guard = ACCESS
        .get_or_init(|| Mutex::new(()))
        .lock()
        .map_err(|_| "app_records_lock")?;
    let path = Path::new(
        v["path"]
            .as_str()
            .filter(|s| !s.is_empty())
            .ok_or("record_path")?,
    );
    match v["op"].as_str() {
        Some("benchmarks.list") => Ok(json!(list(path)?)),
        Some("benchmarks.save") => {
            let result = measurements::validate(&v["result"])?;
            let mut items = list(path)?;
            items.insert(0, result);
            items.truncate(50);
            persistence::write(path, &json!(items))
        }
        Some("benchmarks.export") => {
            let items = v["results"]
                .as_array()
                .ok_or("benchmark_invalid")?
                .iter()
                .map(measurements::validate)
                .collect::<Result<Vec<_>, _>>()?;
            let bytes =
                serde_json::to_vec_pretty(&json!({"format":"ZASKIA-benchmarks-1","results":items}))
                    .map_err(|_| "benchmark_invalid")?;
            persistence::write_bytes(path, &bytes, 4_000_000)?;
            Ok(json!(true))
        }
        Some("diagnostics.read") => Ok(json!(log(path)?)),
        Some("diagnostics.record") => {
            let event = v["event"]
                .as_str()
                .filter(|s| {
                    s.len() <= 64
                        && s.bytes()
                            .all(|c| c.is_ascii_alphanumeric() || b"_-".contains(&c))
                })
                .ok_or("diagnostics_event")?;
            let kind = v["kind"]
                .as_str()
                .filter(|s| {
                    s.len() <= 128
                        && s.bytes()
                            .all(|c| c.is_ascii_alphanumeric() || b"_<> ,".contains(&c))
                })
                .ok_or("diagnostics_kind")?;
            let time = v["time"]
                .as_str()
                .filter(|s| {
                    s.len() <= 64
                        && s.bytes()
                            .all(|c| c.is_ascii_digit() || b"TtZz:+-.".contains(&c))
                })
                .ok_or("diagnostics_time")?;
            let old = log(path)?;
            let mut units = 0;
            let tail: Vec<char> = old
                .chars()
                .rev()
                .take_while(|c| {
                    units += c.len_utf16();
                    units <= 24000
                })
                .collect();
            let old: String = tail.into_iter().rev().collect();
            let text = format!("{old}{time} {event} {kind}\n");
            persistence::write_bytes(path, text.as_bytes(), 100000)?;
            Ok(json!(true))
        }
        _ => Err("unknown_operation".into()),
    }
}
