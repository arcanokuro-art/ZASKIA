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
                    let file = match crate::download_transport::open_exclusive_read(&path) {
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
fn absolute(path: &str) -> Result<PathBuf, String> {
    fs::canonicalize(path)
        .or_else(|_| std::path::absolute(path))
        .map_err(|_| "model_storage_path".into())
}
fn receipt(path: &Path) -> Result<Value, String> {
    let file = crate::download_transport::open_file(path, false, false)?;
    crate::download_transport::file_stamp(&file)
}
struct ImportDirectory {
    path: PathBuf,
    committed: bool,
}
impl Drop for ImportDirectory {
    fn drop(&mut self) {
        if !self.committed {
            let _ = fs::remove_dir_all(&self.path);
        }
    }
}
fn import(v: &Value) -> Result<Value, String> {
    use std::io::{Read, Seek, SeekFrom};
    let source = fs::canonicalize(v["source"].as_str().ok_or("model_storage_path")?)
        .map_err(|_| "model_storage_io")?;
    let mut input = crate::download_transport::open_file(&source, false, false)?;
    let before = crate::download_transport::file_stamp(&input)?;
    let size = before["bytes"]
        .as_u64()
        .filter(|n| *n >= 4 && *n <= i64::MAX as u64)
        .ok_or("model_import_gguf")?;
    let mut magic = [0u8; 4];
    input
        .read_exact(&mut magic)
        .map_err(|_| "model_import_gguf")?;
    if &magic != b"GGUF" {
        return Err("model_import_gguf".into());
    }
    input
        .seek(SeekFrom::Start(0))
        .map_err(|_| "model_storage_io")?;
    let ensured = dispatch(&json!({"op":"modelStorage.ensure","path":v["root"]}))?;
    let root = Path::new(ensured.as_str().ok_or("model_storage_path")?);
    let imports = root.join("imports");
    match fs::create_dir(&imports) {
        Ok(()) => {}
        Err(e) if e.kind() == std::io::ErrorKind::AlreadyExists => {}
        Err(_) => return Err("model_storage_io".into()),
    }
    let metadata = fs::symlink_metadata(&imports).map_err(|_| "model_storage_io")?;
    if !metadata.is_dir() || linked(&metadata) {
        return Err("model_storage_path".into());
    }
    let mut random = [0u8; 16];
    getrandom::getrandom(&mut random).map_err(|_| "model_storage_random")?;
    let folder = imports.join(format!("model-{:032x}", u128::from_be_bytes(random)));
    let builder = fs::DirBuilder::new();
    #[cfg(unix)]
    let builder = {
        use std::os::unix::fs::DirBuilderExt;
        let mut builder = builder;
        builder.mode(0o700);
        builder
    };
    builder.create(&folder).map_err(|_| "model_storage_io")?;
    let mut owned = ImportDirectory {
        path: folder.clone(),
        committed: false,
    };
    let name = Path::new(v["source"].as_str().ok_or("model_storage_path")?)
        .file_name()
        .ok_or("model_storage_path")?;
    let target = folder.join(name);
    let part = folder.join(format!(
        "{}.part",
        name.to_str().ok_or("model_storage_path")?
    ));
    let mut options = fs::OpenOptions::new();
    options.write(true).create_new(true);
    #[cfg(unix)]
    {
        use std::os::unix::fs::OpenOptionsExt;
        options.mode(0o600);
    }
    let mut output = options.open(&part).map_err(|_| "model_storage_io")?;
    let copied =
        std::io::copy(&mut (&mut input).take(size), &mut output).map_err(|_| "model_storage_io")?;
    if copied != size || crate::download_transport::file_stamp(&input)? != before {
        return Err("model_storage_changed".into());
    }
    output.sync_all().map_err(|_| "model_storage_io")?;
    drop(output);
    fs::rename(part, &target).map_err(|_| "model_storage_io")?;
    let result = crate::workspace::display(&target)?;
    owned.committed = true;
    Ok(json!(result))
}
pub fn dispatch(v: &Value) -> Result<Value, String> {
    match v["op"].as_str() {
        Some("modelStorage.import") => import(v),
        Some("modelStorage.singleFile") => {
            let name = v["name"]
                .as_str()
                .ok_or("model_storage_path")?
                .to_ascii_lowercase();
            let bytes = name.as_bytes();
            let split = bytes.len() >= 20 && {
                let tail = &bytes[bytes.len() - 20..];
                tail[0] == b'-'
                    && tail[1..6].iter().all(u8::is_ascii_digit)
                    && &tail[6..10] == b"-of-"
                    && tail[10..15].iter().all(u8::is_ascii_digit)
                    && &tail[15..] == b".gguf"
            };
            Ok(json!(!split))
        }
        Some("modelStorage.inspect") => {
            let source = fs::canonicalize(v["path"].as_str().ok_or("model_storage_path")?)
                .map_err(|_| "model_storage_io")?;
            let receipt = receipt(&source)?;
            Ok(
                json!({"path":crate::workspace::display(&source)?,"bytes":receipt["bytes"],"receipt":receipt}),
            )
        }
        Some("modelStorage.deletePlan") => {
            let target = v["path"].as_str().ok_or("model_storage_path")?;
            let rows = v["rows"]
                .as_array()
                .filter(|r| r.len() <= 2000)
                .ok_or("download_count_limit")?;
            let target = absolute(target)?;
            let mut matching = Vec::new();
            for (index, row) in rows.iter().enumerate() {
                let destination = row["destination"].as_str().ok_or("download_state")?;
                if destination.is_empty() || absolute(destination)? != target {
                    continue;
                }
                if row["finished"] != true || row["running"] == true {
                    return Err("model_download_active".into());
                }
                matching.push(index);
            }
            let selected = v["selected"].as_str().ok_or("model_storage_path")?;
            Ok(
                json!({"matching":matching,"unload":!selected.is_empty() && absolute(selected)?==target}),
            )
        }
        Some("modelStorage.delete") => {
            let target = Path::new(v["path"].as_str().ok_or("model_storage_path")?);
            if !target.is_absolute() {
                return Err("model_storage_path".into());
            }
            let _guard = crate::workspace::WriteGuard::acquire(
                target.parent().ok_or("model_storage_path")?,
            )?;
            let file = crate::download_transport::open_exclusive_read(target)?;
            if crate::download_transport::file_stamp(&file)? != v["receipt"] {
                return Err("model_storage_changed".into());
            }
            fs::remove_file(target).map_err(|_| "model_storage_io")?;
            drop(file);
            Ok(json!(true))
        }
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
