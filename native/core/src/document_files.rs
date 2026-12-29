//! Document IO/cache. Android/macOS PDF decoding remains a platform adapter.
use serde_json::{json, Value};
use std::{
    collections::VecDeque,
    io::Read,
    path::{Path, PathBuf},
    sync::{Mutex, OnceLock},
    time::UNIX_EPOCH,
};
struct Entry {
    path: PathBuf,
    name: String,
    stamp: Value,
    sources: Value,
}
static CACHE: OnceLock<Mutex<VecDeque<Entry>>> = OnceLock::new();
fn cache() -> &'static Mutex<VecDeque<Entry>> {
    CACHE.get_or_init(Default::default)
}
fn inspect(v: &Value) -> Result<Entry, String> {
    let original = Path::new(v["path"].as_str().ok_or("document_path")?);
    let name = v["name"]
        .as_str()
        .map(String::from)
        .or_else(|| {
            original
                .file_name()
                .and_then(|n| n.to_str())
                .map(String::from)
        })
        .ok_or("document_path")?;
    let path = original.canonicalize().map_err(|_| "document_unreadable")?;
    let file = crate::download_transport::open_file(&path, false, false)?;
    let metadata = file.metadata().map_err(|_| "document_unreadable")?;
    if metadata.len() > 10 * 1024 * 1024 {
        return Err("document_file_limit".into());
    }
    let mut stamp = crate::download_transport::file_stamp(&file)?;
    let modified = metadata.modified().map_err(|_| "document_unreadable")?;
    stamp["cacheTime"] = json!(match modified.duration_since(UNIX_EPOCH) {
        Ok(n) => format!("+{}", n.as_nanos()),
        Err(n) => format!("-{}", n.duration().as_nanos()),
    });
    let extension = name.rsplit('.').next().unwrap_or("").to_ascii_lowercase();
    if ![
        "pdf", "txt", "md", "csv", "json", "dart", "py", "js", "ts", "html", "css", "log",
    ]
    .contains(&extension.as_str())
    {
        return Err("document_extension".into());
    }
    let sources = cache()
        .lock()
        .map_err(|_| "document_cache")?
        .iter()
        .find(|e| e.path == path && e.name == name && e.stamp == stamp)
        .map(|e| e.sources.clone())
        .unwrap_or(Value::Null);
    Ok(Entry {
        path,
        name,
        stamp,
        sources,
    })
}
fn complete(v: &Value, entry: Entry, content: Value) -> Result<Value, String> {
    let current = inspect(v)?;
    if current.path != entry.path || current.stamp != entry.stamp {
        return Err("document_changed".into());
    }
    let mut request = json!({"name":entry.name});
    if content.is_array() {
        request["pages"] = content;
    } else {
        request["text"] = content;
    }
    let sources = crate::documents::chunk(&request)?;
    if sources.as_array().is_none_or(Vec::is_empty) {
        return Err("document_empty".into());
    }
    let mut cache = cache().lock().map_err(|_| "document_cache")?;
    cache.retain(|e| e.path != entry.path);
    if cache.len() >= 3 {
        cache.pop_front();
    }
    cache.push_back(Entry {
        sources: sources.clone(),
        ..entry
    });
    Ok(sources)
}
pub fn dispatch(v: &Value) -> Result<Value, String> {
    let entry = inspect(v)?;
    match v["op"].as_str() {
        Some("documentFiles.inspect") => Ok(
            json!({"pdf":entry.name.to_ascii_lowercase().ends_with(".pdf"),"name":entry.name,"stamp":entry.stamp,"cached":entry.sources}),
        ),
        Some("documentFiles.complete") => {
            if entry.stamp != v["stamp"] {
                return Err("document_changed".into());
            }
            let pages = v["pages"].as_array().ok_or("document_pages")?;
            complete(v, entry, json!(pages.iter().take(100).collect::<Vec<_>>()))
        }
        Some("documentFiles.read") => {
            if !entry.sources.is_null() {
                return Ok(entry.sources);
            }
            let content = if entry.name.to_ascii_lowercase().ends_with(".pdf") {
                match v["system"].as_str() {
                    Some("linux") => crate::pdf::read_poppler(&entry.path)?,
                    Some("windows") => {
                        crate::pdf::read(&json!({"path":entry.path,"worker":v["worker"]}))?
                    }
                    _ => return Err("document_platform_required".into()),
                }
            } else {
                let file = crate::download_transport::open_file(&entry.path, false, false)?;
                let mut bytes = Vec::new();
                file.take(10 * 1024 * 1024 + 1)
                    .read_to_end(&mut bytes)
                    .map_err(|_| "document_unreadable")?;
                if bytes.len() > 10 * 1024 * 1024 {
                    return Err("document_file_limit".into());
                }
                json!(String::from_utf8_lossy(&bytes))
            };
            complete(v, entry, content)
        }
        _ => Err("unknown_operation".into()),
    }
}
