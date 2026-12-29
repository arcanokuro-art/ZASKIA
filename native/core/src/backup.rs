//! Portable gzip archive codec and attachment IO. No imported path grants access.
use base64::{engine::general_purpose::STANDARD, Engine};
use flate2::{read::MultiGzDecoder, write::GzEncoder, Compression};
use serde_json::{json, Map, Value};
use std::{
    collections::HashSet,
    fs::{self, File, OpenOptions},
    io::{self, Read, Write},
    path::{Path, PathBuf},
};
const LIMIT: usize = 64 * 1024 * 1024;
const ATTACHMENTS: usize = LIMIT / 2;
const MAX_FILES: usize = 20_000;
fn token() -> Result<String, String> {
    let mut bytes = [0u8; 16];
    getrandom::getrandom(&mut bytes).map_err(|_| "backup-random")?;
    Ok(format!("{:032x}", u128::from_be_bytes(bytes)))
}
fn regular(path: &Path) -> Result<Option<fs::Metadata>, String> {
    match fs::symlink_metadata(path) {
        Ok(meta) => {
            #[cfg(windows)]
            {
                use std::os::windows::fs::MetadataExt;
                if meta.file_attributes() & 0x400 != 0 {
                    return Err("backup-linked-file".into());
                }
            }
            if !meta.is_file() || meta.file_type().is_symlink() {
                return Err("backup-not-regular".into());
            }
            Ok(Some(meta))
        }
        Err(error) if error.kind() == io::ErrorKind::NotFound => Ok(None),
        Err(_) => Err("backup-read".into()),
    }
}
fn open_read(path: &Path) -> Result<File, String> {
    regular(path)?.ok_or("backup-missing")?;
    let mut options = OpenOptions::new();
    options.read(true);
    #[cfg(unix)]
    {
        use std::os::unix::fs::OpenOptionsExt;
        options.custom_flags(libc::O_NOFOLLOW);
    }
    #[cfg(windows)]
    {
        use std::os::windows::fs::OpenOptionsExt;
        options.custom_flags(0x00200000);
    }
    let file = options.open(path).map_err(|_| "backup-read")?;
    let meta = file.metadata().map_err(|_| "backup-read")?;
    #[cfg(windows)]
    {
        use std::os::windows::fs::MetadataExt;
        if meta.file_attributes() & 0x400 != 0 {
            return Err("backup-linked-file".into());
        }
    }
    if !meta.is_file() {
        return Err("backup-not-regular".into());
    }
    if !fs4::fs_std::FileExt::try_lock_shared(&file).map_err(|_| "backup-busy")? {
        return Err("backup-busy".into());
    }
    Ok(file)
}
fn create(path: &Path) -> Result<File, String> {
    let mut options = OpenOptions::new();
    options.write(true).create_new(true);
    #[cfg(unix)]
    {
        use std::os::unix::fs::OpenOptionsExt;
        options.mode(0o600);
    }
    options.open(path).map_err(|_| "backup-create".into())
}
fn lists<'a>(data: &'a Value, out: &mut Vec<&'a Value>) -> Result<(), String> {
    for key in ["attachments", "references"] {
        if !data[key].is_null() {
            out.push(&data[key]);
        }
    }
    if let Some(messages) = data.get("messages").filter(|v| !v.is_null()) {
        for message in messages.as_array().ok_or("backup-project-invalid")? {
            if !message["attachments"].is_null() {
                out.push(&message["attachments"]);
            }
        }
    }
    if let Some(branches) = data.get("branches").filter(|v| !v.is_null()) {
        for branch in branches.as_array().ok_or("backup-project-invalid")? {
            if let Some(messages) = branch.get("messages").filter(|v| !v.is_null()) {
                for message in messages.as_array().ok_or("backup-project-invalid")? {
                    if !message["attachments"].is_null() {
                        out.push(&message["attachments"]);
                    }
                }
            }
        }
    }
    Ok(())
}
fn referenced(payload: &Value) -> Result<Vec<String>, String> {
    let mut lists_to_scan = Vec::new();
    for project in payload["projects"].as_array().ok_or("backup-projects")? {
        lists(&project["data"], &mut lists_to_scan)?;
    }
    let mut seen = HashSet::new();
    let mut paths = Vec::new();
    for list in lists_to_scan {
        for item in list.as_array().ok_or("backup-attachment-invalid")? {
            let item = item.as_object().ok_or("backup-attachment-invalid")?;
            let Some(path) = item.get("path").filter(|v| !v.is_null()) else {
                continue;
            };
            let path = path.as_str().ok_or("backup-attachment-invalid")?;
            if seen.insert(path.to_string()) {
                if seen.len() > MAX_FILES {
                    return Err("backup-file-count".into());
                }
                paths.push(path.to_string());
            }
        }
    }
    Ok(paths)
}
fn validate(payload: &Value) -> Result<(), String> {
    if !matches!(
        payload["format"].as_str(),
        Some("ZASKIA-1" | "ZASKIA-2" | "ZASKIA-3")
    ) {
        return Err("backup-format".into());
    }
    let projects = payload["projects"]
        .as_array()
        .filter(|p| p.len() <= 1000)
        .ok_or("backup-projects")?;
    for project in projects {
        if !project["name"].is_string() || !project["data"].is_object() {
            return Err("backup-project-invalid".into());
        }
    }
    if !payload["files"].is_object() {
        return Err("backup-files-invalid".into());
    }
    Ok(())
}
struct Limited<W> {
    inner: W,
    used: usize,
    exceeded: bool,
}
impl<W: Write> Write for Limited<W> {
    fn write(&mut self, bytes: &[u8]) -> io::Result<usize> {
        if bytes.len() > LIMIT.saturating_sub(self.used) {
            self.exceeded = true;
            return Err(io::Error::other("backup-size-limit"));
        }
        let count = self.inner.write(bytes)?;
        self.used += count;
        Ok(count)
    }
    fn flush(&mut self) -> io::Result<()> {
        self.inner.flush()
    }
}
fn export(request: &Value) -> Result<Value, String> {
    let target = Path::new(request["path"].as_str().ok_or("backup-path")?);
    regular(target)?;
    let parent = target
        .parent()
        .filter(|p| !p.as_os_str().is_empty())
        .unwrap_or(Path::new("."));
    let parent = fs::canonicalize(parent).map_err(|_| "backup-directory")?;
    let target = parent.join(target.file_name().ok_or("backup-path")?);
    let mut payload = request["payload"].clone();
    if !payload.is_object() {
        return Err("backup-payload".into());
    }
    payload["files"] = json!({});
    validate(&payload)?;
    let references = referenced(&payload)?;
    let mut files = Map::new();
    let mut total = 0usize;
    for original in references {
        let path = Path::new(&original);
        let Some(meta) = regular(path)? else {
            continue;
        };
        if meta.len() > ATTACHMENTS.saturating_sub(total) as u64 {
            return Err("backup-attachment-limit".into());
        }
        let mut data = Vec::new();
        open_read(path)?
            .take((ATTACHMENTS - total + 1) as u64)
            .read_to_end(&mut data)
            .map_err(|_| "backup-read")?;
        total = total
            .checked_add(data.len())
            .filter(|n| *n <= ATTACHMENTS)
            .ok_or("backup-attachment-limit")?;
        files.insert(original, json!(STANDARD.encode(data)));
    }
    payload["files"] = json!(files);
    let temporary = parent.join(format!(".zaskia-backup-{}.tmp", token()?));
    let result = (|| {
        let file = create(&temporary)?;
        let compressed = Limited {
            inner: file,
            used: 0,
            exceeded: false,
        };
        let encoder = GzEncoder::new(compressed, Compression::default());
        let mut writer = Limited {
            inner: encoder,
            used: 0,
            exceeded: false,
        };
        if serde_json::to_writer(&mut writer, &payload).is_err() {
            return Err(if writer.exceeded {
                "backup-size-limit"
            } else {
                "backup-write"
            }
            .into());
        }
        let compressed = writer.inner.finish().map_err(|_| "backup-write")?;
        compressed.inner.sync_all().map_err(|_| "backup-write")?;
        drop(compressed);
        // A linked/replaced destination is never followed or truncated.
        regular(&target)?;
        fs::rename(&temporary, &target).map_err(|_| "backup-commit")?;
        #[cfg(unix)]
        {
            if let Ok(dir) = File::open(&parent) {
                let _ = dir.sync_all();
            }
        }
        Ok(json!({"attachments":total}))
    })();
    if result.is_err() {
        let _ = fs::remove_file(&temporary);
    }
    result
}
fn unpack(request: &Value) -> Result<Value, String> {
    let source = Path::new(request["path"].as_str().ok_or("backup-path")?);
    let file = open_read(source)?;
    if file.metadata().map_err(|_| "backup-read")?.len() > LIMIT as u64 {
        return Err("backup-size-limit".into());
    }
    let mut bytes = Vec::new();
    MultiGzDecoder::new(file.take((LIMIT + 1) as u64))
        .take((LIMIT + 1) as u64)
        .read_to_end(&mut bytes)
        .map_err(|_| "backup-gzip")?;
    if bytes.len() > LIMIT {
        return Err("backup-size-limit".into());
    }
    let mut payload: Value = serde_json::from_slice(&bytes).map_err(|_| "backup-json")?;
    drop(bytes);
    validate(&payload)?;
    let selected: HashSet<String> = referenced(&payload)?.into_iter().collect();
    if payload["files"]
        .as_object()
        .ok_or("backup-files-invalid")?
        .len()
        > MAX_FILES
    {
        return Err("backup-file-count".into());
    }
    let root = Path::new(request["directory"].as_str().ok_or("backup-directory")?);
    let meta = fs::symlink_metadata(root).map_err(|_| "backup-directory")?;
    #[cfg(windows)]
    {
        use std::os::windows::fs::MetadataExt;
        if meta.file_attributes() & 0x400 != 0 {
            return Err("backup-directory".into());
        }
    }
    if !meta.is_dir() || meta.file_type().is_symlink() {
        return Err("backup-directory".into());
    }
    let root = fs::canonicalize(root).map_err(|_| "backup-directory")?;
    let mut created = Vec::<PathBuf>::new();
    let result = (|| {
        let mut paths = Map::new();
        let mut total = 0usize;
        let prefix = token()?;
        for (original, encoded) in payload["files"].as_object().ok_or("backup-files-invalid")? {
            let encoded = encoded.as_str().ok_or("backup-files-invalid")?;
            if encoded.len() / 4 * 3 > ATTACHMENTS.saturating_sub(total) + 2 {
                return Err("backup-attachment-limit".into());
            }
            let data = STANDARD.decode(encoded).map_err(|_| "backup-base64")?;
            total = total
                .checked_add(data.len())
                .filter(|n| *n <= ATTACHMENTS)
                .ok_or("backup-attachment-limit")?;
            // Extraneous archive entries are validated and budgeted but never
            // written. Only attachments referenced by conversations are staged.
            if !selected.contains(original) {
                continue;
            }
            let path = root.join(format!(".zaskia-restore-{prefix}-{}", created.len()));
            let mut file = create(&path)?;
            created.push(path.clone());
            file.write_all(&data)
                .and_then(|_| file.sync_all())
                .map_err(|_| "backup-write")?;
            paths.insert(original.clone(), json!(path.to_str().ok_or("backup-path")?));
        }
        payload["files"] = json!(paths);
        Ok(payload)
    })();
    if result.is_err() {
        for file in created {
            let _ = fs::remove_file(file);
        }
    }
    result
}
pub fn dispatch(request: &Value) -> Result<Value, String> {
    match request["op"].as_str() {
        Some("backups.export") => export(request),
        Some("backups.unpack") => unpack(request),
        Some("backups.project") => project(request),
        _ => Err("unknown_operation".into()),
    }
}

fn restore_items(
    value: &Value,
    files: &Map<String, Value>,
    root: &Value,
    id: &Value,
    paths: &mut Map<String, Value>,
) -> Result<Value, String> {
    let mut output = Vec::new();
    if value.is_null() {
        return Ok(json!(output));
    }
    for value in value.as_array().ok_or("backup-attachment-invalid")? {
        let mut item = value
            .as_object()
            .ok_or("backup-attachment-invalid")?
            .clone();
        if !item.get("name").is_some_and(Value::is_string)
            || !item.get("image").is_some_and(Value::is_boolean)
        {
            return Err("backup-attachment-invalid".into());
        }
        let old = item
            .get("path")
            .and_then(Value::as_str)
            .ok_or("backup-attachment-invalid")?
            .to_string();
        let Some(source) = files.get(&old) else {
            continue;
        };
        if !source.is_string() {
            return Err("backup-files-invalid".into());
        }
        if !paths.contains_key(&old) {
            let copied = crate::records::dispatch(
                &json!({"op":"projects.copyAttachment","root":root,"id":id,"source":source}),
            )?;
            paths.insert(old.clone(), copied);
        }
        item.insert("path".into(), paths[&old].clone());
        output.push(json!(item));
    }
    Ok(json!(output))
}
fn restore_messages(
    value: &mut Value,
    files: &Map<String, Value>,
    root: &Value,
    id: &Value,
    paths: &mut Map<String, Value>,
) -> Result<(), String> {
    if value.is_null() {
        return Ok(());
    }
    for message in value.as_array_mut().ok_or("backup-project-invalid")? {
        let message = message.as_object_mut().ok_or("backup-project-invalid")?;
        let items = restore_items(
            message.get("attachments").unwrap_or(&Value::Null),
            files,
            root,
            id,
            paths,
        )?;
        message.insert("attachments".into(), items);
    }
    Ok(())
}
fn project(request: &Value) -> Result<Value, String> {
    let entry = &request["entry"];
    let mut data = entry["data"]
        .as_object()
        .ok_or("backup-project-invalid")?
        .clone();
    if !entry["name"].is_string() {
        return Err("backup-project-invalid".into());
    }
    let files = request["files"].as_object().ok_or("backup-files-invalid")?;
    let root = &request["root"];
    let mut project = crate::records::dispatch(
        &json!({"op":"projects.create","root":root,"name":entry["name"]}),
    )?;
    let id = project["id"].clone();
    let result = (|| {
        let mut paths = Map::new();
        for key in ["attachments", "references"] {
            let items = restore_items(
                data.get(key).unwrap_or(&Value::Null),
                files,
                root,
                &id,
                &mut paths,
            )?;
            data.insert(key.into(), items);
        }
        if let Some(messages) = data.get_mut("messages") {
            restore_messages(messages, files, root, &id, &mut paths)?;
        }
        if let Some(branches) = data.get_mut("branches").filter(|v| !v.is_null()) {
            for branch in branches.as_array_mut().ok_or("backup-project-invalid")? {
                let branch = branch.as_object_mut().ok_or("backup-project-invalid")?;
                if let Some(messages) = branch.get_mut("messages") {
                    restore_messages(messages, files, root, &id, &mut paths)?;
                }
            }
        }
        let mut options = Map::new();
        if let Some(incoming) = entry.get("options").filter(|v| !v.is_null()) {
            for (key, value) in incoming.as_object().ok_or("backup-project-invalid")? {
                if (["pinned", "archived", "locked"].contains(&key.as_str()) && value.is_boolean())
                    || (key == "folder" && value.is_string())
                {
                    options.insert(key.clone(), value.clone());
                }
            }
        }
        project["data"] = json!(data);
        project["options"] = json!(options);
        crate::records::dispatch(
            &json!({"op":"projects.save","root":root,"project":project,"preserveOptions":false}),
        )?;
        // The restore coordinator needs identity/options only, not a second
        // copy of the conversation body across the ABI.
        project["data"] = json!({});
        Ok(project)
    })();
    if result.is_err()
        && crate::records::dispatch(&json!({"op":"projects.remove","root":root,"id":id})).is_err()
    {
        return Err("backup-project-rollback-failed".into());
    }
    result
}
