//! Model-directory IO. Roots are selected by trusted platform UI, never tools.
use serde_json::{json, Value};
use std::{
    collections::HashSet,
    fs,
    path::{Path, PathBuf},
};
fn linked(metadata: &fs::Metadata) -> bool {
    #[cfg(windows)]
    {
        use std::os::windows::fs::MetadataExt;
        if metadata.file_attributes() & 0x400 != 0 {
            return true;
        }
    }
    metadata.file_type().is_symlink()
}
fn canonical(path: &str) -> Result<Option<PathBuf>, String> {
    if path.is_empty() {
        return Err("model_storage_path".into());
    }
    match fs::canonicalize(path) {
        Ok(path) => {
            if path.is_dir() {
                Ok(Some(path))
            } else {
                Err("model_storage_path".into())
            }
        }
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => Ok(None),
        Err(_) => Err("model_storage_io".into()),
    }
}
fn managed(path: &Path) -> bool {
    let names: Vec<_> = path.iter().map(|p| p.to_string_lossy()).collect();
    if names.len() == 3
        && names[0] == "imports"
        && names[1].starts_with("model-")
        && names[1].len() > 6
    {
        return names[2].ends_with(".part") && names[2].len() > 5;
    }
    if names.len() < 3 || names[1].len() != 40 || !names[1].bytes().all(|c| c.is_ascii_hexdigit()) {
        return false;
    }
    let repo = names[0].as_bytes();
    let repo = repo
        .windows(2)
        .enumerate()
        .any(|(i, c)| c == b"--" && i > 0 && i + 2 < repo.len());
    let tail = names[2..].join("/");
    repo && tail.len() > 5 && tail.to_ascii_lowercase().ends_with(".part")
}
fn scan(root: &Path, delete: bool, seen: &mut HashSet<PathBuf>) -> Result<u64, String> {
    let mut stack = vec![root.to_path_buf()];
    let mut count = 0u64;
    let mut inspected = 0usize;
    while let Some(directory) = stack.pop() {
        let meta = fs::symlink_metadata(&directory).map_err(|_| "model_storage_io")?;
        if linked(&meta) || !meta.is_dir() {
            continue;
        }
        for entry in fs::read_dir(&directory).map_err(|_| "model_storage_io")? {
            let entry = entry.map_err(|_| "model_storage_io")?;
            let path = entry.path();
            inspected += 1;
            if inspected > 100_000 {
                return Err("model_storage_limit".into());
            }
            let metadata = fs::symlink_metadata(&path).map_err(|_| "model_storage_io")?;
            if linked(&metadata) {
                continue;
            }
            if metadata.is_dir() {
                stack.push(path);
                continue;
            }
            if !metadata.is_file() {
                continue;
            }
            if delete {
                if managed(path.strip_prefix(root).map_err(|_| "model_storage_path")?) {
                    let parent = path.parent().ok_or("model_storage_path")?;
                    let _guard = crate::workspace::WriteGuard::acquire(parent)?;
                    let file = match crate::download_transport::open_file(&path, true, false) {
                        Ok(file) => file,
                        Err(error) if error == "transfer_busy" => continue,
                        Err(_) => return Err("model_storage_io".into()),
                    };
                    let current = fs::symlink_metadata(&path).map_err(|_| "model_storage_io")?;
                    if linked(&current) || !current.is_file() {
                        return Err("model_storage_changed".into());
                    }
                    if !seen.insert(path.clone()) {
                        continue;
                    }
                    fs::remove_file(path).map_err(|_| "model_storage_io")?;
                    drop(file);
                    count += 1;
                }
            } else {
                if !seen.insert(path) {
                    continue;
                }
                count = count
                    .checked_add(metadata.len())
                    .ok_or("model_storage_size")?;
            }
        }
    }
    Ok(count)
}
pub fn dispatch(v: &Value) -> Result<Value, String> {
    match v["op"].as_str() {
        Some("modelStorage.ensure") => {
            let path = v["path"]
                .as_str()
                .filter(|s| !s.is_empty())
                .ok_or("model_storage_path")?;
            fs::create_dir_all(path).map_err(|_| "model_storage_io")?;
            let root = canonical(path)?.ok_or("model_storage_path")?;
            Ok(json!(crate::workspace::display(&root)?))
        }
        Some("modelStorage.size") => {
            let root = canonical(v["path"].as_str().ok_or("model_storage_path")?)?;
            Ok(json!(match root {
                None => 0,
                Some(root) => scan(&root, false, &mut HashSet::new())?,
            }))
        }
        Some("modelStorage.clearPartial") => {
            let roots = v["roots"]
                .as_array()
                .filter(|r| r.len() <= 1000)
                .ok_or("model_storage_roots")?;
            let mut seen = HashSet::new();
            let mut count = 0u64;
            // Canonical roots are collected before scanning: duplicates cannot
            // cause double removal; empty preferences never resolve to cwd.
            let mut unique = HashSet::new();
            let mut paths = Vec::new();
            for root in roots {
                let root = root.as_str().ok_or("model_storage_path")?;
                if root.is_empty() {
                    continue;
                }
                if let Some(root) = canonical(root)? {
                    if unique.insert(root.clone()) {
                        paths.push(root);
                    }
                }
            }
            // Visit parents first; only deleted files enter the shared set,
            // so a nested root still gets its own relative-path policy.
            paths.sort_by_key(|p| p.components().count());
            for root in paths {
                count += scan(&root, true, &mut seen)?;
            }
            Ok(json!(count))
        }
        _ => Err("unknown_operation".into()),
    }
}
