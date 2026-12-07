//! Bounded, read-only discovery. Never follows directory or file symlinks.
use serde_json::{json, Value};
use std::{collections::BTreeSet, fs, path::PathBuf};
pub fn scan(v: &Value) -> Result<Value, String> {
    let roots = v["roots"]
        .as_array()
        .filter(|r| r.len() <= 64)
        .ok_or("invalid_model_roots")?;
    let external = v["external"].as_bool().unwrap_or(false);
    let mut pending = Vec::new();
    let mut visited = BTreeSet::new();
    let mut files = BTreeSet::new();
    let mut unreadable = 0;
    for root in roots {
        let root = root
            .as_str()
            .filter(|r| !r.is_empty())
            .ok_or("invalid_model_root")?;
        if let Ok(path) = fs::canonicalize(root) {
            pending.push((path, 0usize));
        }
    }
    let mut entries = 0usize;
    while let Some((dir, depth)) = pending.pop() {
        // Entries can disappear/change during traversal. Do not traverse a
        // directory replaced with a symlink between read_dir calls.
        let Ok(metadata) = fs::symlink_metadata(&dir) else {
            unreadable += 1;
            continue;
        };
        if metadata.file_type().is_symlink() || fs::canonicalize(&dir).map_or(true, |p| p != dir) {
            continue;
        }
        if !visited.insert(dir.clone()) {
            continue;
        }
        let listing = match fs::read_dir(&dir) {
            Ok(l) => l,
            Err(_) => {
                unreadable += 1;
                continue;
            }
        };
        for item in listing {
            entries += 1;
            if entries > 100_000 {
                return Err("model_scan_entry_limit".into());
            }
            let item = match item {
                Ok(i) => i,
                Err(_) => {
                    unreadable += 1;
                    continue;
                }
            };
            let ty = match item.file_type() {
                Ok(t) => t,
                Err(_) => {
                    unreadable += 1;
                    continue;
                }
            };
            if ty.is_symlink() {
                continue;
            }
            let path: PathBuf = item.path();
            if ty.is_dir() {
                if depth >= 64 {
                    return Err("model_scan_depth_limit".into());
                }
                pending.push((path, depth + 1));
            } else if ty.is_file() {
                let ext = path
                    .extension()
                    .and_then(|s| s.to_str())
                    .unwrap_or("")
                    .to_ascii_lowercase();
                if ext == "gguf"
                    || external
                        && matches!(
                            ext.as_str(),
                            "safetensors" | "onnx" | "bin" | "pt" | "pth" | "model"
                        )
                {
                    if let Ok(canonical) = fs::canonicalize(&path) {
                        if canonical != path {
                            continue;
                        }
                        // Non-Unicode paths cannot be opened through the UTF-8 ABI.
                        if let Some(s) = canonical.to_str() {
                            // Match Dart's canonical-path DTO convention. Keep
                            // the verbatim Windows prefix for filesystem checks,
                            // remove it only in the path returned to Flutter.
                            let display = if cfg!(windows) {
                                if let Some(unc) = s.strip_prefix(r"\\?\UNC\") {
                                    format!(r"\\{}", unc)
                                } else {
                                    s.strip_prefix(r"\\?\").unwrap_or(s).to_owned()
                                }
                            } else {
                                s.to_owned()
                            };
                            files.insert(display);
                        }
                    }
                    if files.len() > 20_000 {
                        return Err("model_scan_file_limit".into());
                    }
                }
            }
        }
    }
    Ok(json!({"files":files,"visitedEntries":entries,"unreadableDirectoriesOrEntries":unreadable}))
}
