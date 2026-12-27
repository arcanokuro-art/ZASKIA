//! Owned application records, never agent tools. Roots come from platform storage.
use crate::persistence;
use serde_json::{json, Value};
use std::{
    fs, io,
    path::{Path, PathBuf},
    sync::{Mutex, OnceLock},
    time::{SystemTime, UNIX_EPOCH},
};
const PROJECT_LIMIT: usize = 32 * 1024 * 1024;
static OPERATIONS: OnceLock<Mutex<()>> = OnceLock::new();
fn lock() -> Result<std::sync::MutexGuard<'static, ()>, String> {
    OPERATIONS
        .get_or_init(|| Mutex::new(()))
        .lock()
        .map_err(|_| "record_lock_failed".into())
}
pub fn random_id(prefix: &str) -> Result<String, String> {
    let mut random = [0u8; 16];
    getrandom::getrandom(&mut random).map_err(|_| "secure_random_unavailable")?;
    let h = b"0123456789abcdef";
    let s: String = random
        .iter()
        .flat_map(|b| [h[(b >> 4) as usize] as char, h[(b & 15) as usize] as char])
        .collect();
    Ok(format!("{prefix}{s}"))
}
pub fn task_id() -> Result<String, String> {
    let time = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_err(|_| "clock_unavailable")?
        .as_micros();
    let mut r = [0; 4];
    getrandom::getrandom(&mut r).map_err(|_| "secure_random_unavailable")?;
    Ok(format!("{time}-{}", u32::from_le_bytes(r)))
}
fn millis() -> Result<u64, String> {
    Ok(SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_err(|_| "clock_unavailable")?
        .as_millis() as u64)
}
pub fn component(id: &str) -> Result<(), String> {
    if id.is_empty()
        || id.len() > 160
        || !id
            .bytes()
            .all(|c| c.is_ascii_alphanumeric() || c == b'-' || c == b'_')
    {
        return Err("invalid_record_id".into());
    }
    Ok(())
}
fn root(path: &Path, create: bool) -> Result<Option<PathBuf>, String> {
    if create {
        fs::create_dir_all(path).map_err(|_| "record_directory_failed")?;
    }
    match fs::canonicalize(path) {
        Ok(p) => {
            if p.is_dir() {
                Ok(Some(p))
            } else {
                Err("record_directory_failed".into())
            }
        }
        Err(e) if e.kind() == io::ErrorKind::NotFound => Ok(None),
        Err(_) => Err("record_directory_failed".into()),
    }
}
fn child(root: &Path, id: &str) -> Result<PathBuf, String> {
    component(id)?;
    let dir = root.join(id);
    let meta = fs::symlink_metadata(&dir).map_err(|_| "record_directory_missing")?;
    if !meta.is_dir()
        || meta.file_type().is_symlink()
        || fs::canonicalize(&dir).map_err(|_| "record_directory_missing")? != dir
    {
        return Err("record_directory_changed".into());
    }
    Ok(dir)
}
pub(crate) fn display(path: &Path) -> Result<String, String> {
    let s = path.to_str().ok_or("path_not_utf8")?;
    Ok(if cfg!(windows) {
        if let Some(rest) = s.strip_prefix(r"\\?\UNC\") {
            format!(r"\\{}", rest)
        } else {
            s.strip_prefix(r"\\?\").unwrap_or(s).into()
        }
    } else {
        s.into()
    })
}
fn project(v: &Value) -> Result<Value, String> {
    let id = v["id"].as_str().ok_or("invalid_project")?;
    component(id)?;
    if !v["name"].is_string()
        || !v["updated"].is_i64()
        || !v["data"].is_object()
        || !v["options"].is_null() && !v["options"].is_object()
    {
        return Err("invalid_project".into());
    }
    let mut p = v.clone();
    if p["options"].is_null() {
        p["options"] = json!({});
    }
    Ok(p)
}
pub fn dispatch(v: &Value) -> Result<Value, String> {
    let op = v["op"].as_str().ok_or("missing_op")?;
    if op == "tasks.newId" {
        return Ok(json!(task_id()?));
    }
    let _guard = lock()?;
    let root_path = Path::new(v["root"].as_str().ok_or("missing_root")?);
    let create = matches!(op, "projects.create" | "tasks.save");
    let Some(root) = root(root_path, create)? else {
        return match op {
            "projects.list" | "projects.summaries" => Ok(json!({"projects":[],"unreadable":[]})),
            "tasks.list" | "tasks.export" => Ok(json!([])),
            _ => Err("record_directory_missing".into()),
        };
    };
    match op {
        "projects.create" => {
            let name = v["name"].as_str().ok_or("invalid_project_name")?;
            let updated = millis()?;
            let id = random_id("project-")?;
            let dir = root.join(&id);
            fs::create_dir(&dir).map_err(|_| "record_create_failed")?;
            let p = json!({"id":id,"name":name,"updated":updated,"data":{},"options":{}});
            if let Err(e) = persistence::write(&dir.join("project.json"), &p) {
                let _ = fs::remove_dir(&dir);
                return Err(e);
            }
            Ok(p)
        }
        "projects.list" | "projects.summaries" => {
            let summaries = op == "projects.summaries";
            let mut projects = Vec::new();
            let mut unreadable = Vec::new();
            let mut bytes = 0usize;
            let mut count = 0;
            for item in fs::read_dir(&root).map_err(|_| "record_unreadable")? {
                count += 1;
                if count > 20_000 {
                    return Err("project_count_limit".into());
                }
                let Ok(item) = item else {
                    continue;
                };
                let Some(id) = item.file_name().to_str().map(str::to_owned) else {
                    continue;
                };
                if id.starts_with('.') || !item.file_type().is_ok_and(|t| t.is_dir()) {
                    continue;
                }
                let result: Result<Option<Value>, String> = (|| {
                    let dir = child(&root, &id)?;
                    let Some(p) =
                        persistence::read_limited(&dir.join("project.json"), PROJECT_LIMIT as u64)?
                    else {
                        return Ok(None);
                    };
                    let mut p = project(&p)?;
                    if p["id"] != id {
                        return Err("project_id_mismatch".into());
                    }
                    if summaries {
                        p["data"] = json!({});
                    }
                    Ok(Some(p))
                })();
                match result {
                    Ok(Some(p)) => {
                        bytes += serde_json::to_vec(&p).map_err(|_| "invalid_project")?.len();
                        if bytes > 64 * 1024 * 1024 {
                            return Err("project_list_limit".into());
                        }
                        projects.push(p);
                    }
                    Ok(None) => {}
                    Err(code) => {
                        unreadable.push(json!({"id":id,"code":code}));
                        if summaries {
                            projects.push(json!({"id":id,"name":id,"updated":0,"data":{},"options":{},"loadError":code}));
                        }
                    }
                }
            }
            projects.sort_by(|a, b| {
                b["updated"]
                    .as_i64()
                    .cmp(&a["updated"].as_i64())
                    .then(a["id"].as_str().cmp(&b["id"].as_str()))
            });
            Ok(json!({"projects":projects,"unreadable":unreadable}))
        }
        "projects.read" => {
            let id = v["id"].as_str().ok_or("invalid_record_id")?;
            let dir = child(&root, id)?;
            let p = project(
                &persistence::read_limited(&dir.join("project.json"), PROJECT_LIMIT as u64)?
                    .ok_or("project_missing")?,
            )?;
            if p["id"] != id {
                return Err("project_id_mismatch".into());
            }
            Ok(p)
        }
        "projects.save" => {
            let mut p = project(&v["project"])?;
            let dir = child(&root, p["id"].as_str().unwrap())?;
            let file = dir.join("project.json");
            if v["preserveOptions"] == true {
                let old = persistence::read_limited(&file, PROJECT_LIMIT as u64)?
                    .ok_or("project_missing")?;
                p["name"] = old["name"].clone();
                p["options"] = old["options"].as_object().map_or(json!({}), |m| json!(m));
            }
            persistence::write_limited(&file, &p, PROJECT_LIMIT)?;
            Ok(json!(true))
        }
        "projects.configure" => {
            let dir = child(&root, v["id"].as_str().ok_or("invalid_record_id")?)?;
            let file = dir.join("project.json");
            let mut p = project(
                &persistence::read_limited(&file, PROJECT_LIMIT as u64)?
                    .ok_or("project_missing")?,
            )?;
            if !v["name"].is_null() {
                p["name"] = json!(v["name"].as_str().ok_or("invalid_project_name")?);
            }
            let options = v["options"].as_object().ok_or("invalid_project_options")?;
            for (k, value) in options {
                p["options"][k] = value.clone();
            }
            persistence::write_limited(&file, &p, PROJECT_LIMIT)?;
            Ok(json!(true))
        }
        "projects.remove" => {
            let id = v["id"].as_str().ok_or("invalid_record_id")?;
            let dir = child(&root, id)?;
            let removed = root.join(random_id(&format!(".deleted-{id}-"))?);
            fs::rename(&dir, &removed).map_err(|_| "project_remove_failed")?;
            if fs::remove_dir_all(&removed).is_err() {
                let _ = fs::rename(&removed, &dir);
                return Err("project_remove_failed".into());
            }
            Ok(json!(true))
        }
        "projects.copyAttachment" => {
            let dir = child(&root, v["id"].as_str().ok_or("invalid_record_id")?)?;
            let source = Path::new(v["source"].as_str().ok_or("invalid_attachment")?);
            if !source.is_file() {
                return Err("invalid_attachment".into());
            }
            let attachment = dir.join(random_id("attachment-")?);
            fs::create_dir(&attachment).map_err(|_| "attachment_copy_failed")?;
            let target = attachment.join("content");
            if fs::copy(source, &target).is_err() {
                let _ = fs::remove_dir_all(&attachment);
                return Err("attachment_copy_failed".into());
            }
            Ok(json!(display(&target)?))
        }
        "tasks.save" => {
            let task = task(&v["task"])?;
            persistence::write(
                &root.join(format!("{}.json", task["id"].as_str().unwrap())),
                &task,
            )?;
            Ok(json!(true))
        }
        "tasks.list" | "tasks.export" => {
            let all = op == "tasks.export";
            let mut candidates = Vec::new();
            let mut count = 0;
            for item in fs::read_dir(&root).map_err(|_| "record_unreadable")? {
                count += 1;
                if count > 20_000 {
                    return Err("task_count_limit".into());
                }
                let Ok(item) = item else {
                    continue;
                };
                if item.file_type().is_ok_and(|t| t.is_file())
                    && item.path().extension().is_some_and(|e| e == "json")
                {
                    candidates.push(item.path());
                }
            }
            candidates.sort_by(|a, b| b.cmp(a));
            let mut tasks = Vec::new();
            let mut total = 0;
            for file in candidates.iter().take(1000) {
                let result: Result<Option<Value>, String> = (|| {
                    let mut t = task(&persistence::read(file)?.ok_or("task_missing")?)?;
                    if file.file_stem().and_then(|s| s.to_str()) != t["id"].as_str() {
                        return Err("task_id_mismatch".into());
                    }
                    if !all && t["project"] != v["project"] {
                        return Ok(None);
                    };
                    if matches!(t["status"].as_str(), Some("running" | "approval")) {
                        t["status"] = json!("interrupted");
                        if !all {
                            persistence::write(file, &t)?;
                        }
                    }
                    Ok(Some(t))
                })();
                if let Ok(Some(t)) = result {
                    total += serde_json::to_vec(&t).map_err(|_| "invalid_task")?.len();
                    if total > 32 * 1024 * 1024 {
                        return Err("task_export_limit".into());
                    }
                    tasks.push(t);
                    if !all && tasks.len() >= 25 {
                        break;
                    }
                }
            }
            Ok(json!(tasks))
        }
        "tasks.remove" => {
            let id = v["id"].as_str().ok_or("task_id")?;
            task_component(id)?;
            let file = root.join(format!("{id}.json"));
            if fs::symlink_metadata(&file).is_ok_and(|m| m.file_type().is_symlink()) {
                return Err("record_not_regular".into());
            }
            fs::remove_file(file).map_err(|_| "task_remove_failed")?;
            Ok(json!(true))
        }
        _ => Err("unknown_record_operation".into()),
    }
}
pub fn task_component(id: &str) -> Result<(), String> {
    let Some((a, b)) = id.split_once('-') else {
        return Err("task_id".into());
    };
    if a.is_empty()
        || b.is_empty()
        || id.len() > 160
        || !a.bytes().chain(b.bytes()).all(|c| c.is_ascii_digit())
    {
        return Err("task_id".into());
    }
    Ok(())
}
pub fn task(v: &Value) -> Result<Value, String> {
    if v["version"] != 1 {
        return Err("task_version".into());
    }
    task_component(v["id"].as_str().ok_or("task_id")?)?;
    for key in ["project", "goal", "workspace", "status", "answer"] {
        if !v[key].is_string() {
            return Err("invalid_task".into());
        }
    }
    let events = v["events"].as_array().ok_or("invalid_task")?;
    if events.iter().any(|e| !e.is_object()) {
        return Err("invalid_task".into());
    }
    let mut out = v.clone();
    for key in ["model", "skill"] {
        if out[key].is_null() {
            out[key] = json!("");
        } else if !out[key].is_string() {
            return Err("invalid_task".into());
        }
    }
    if serde_json::to_vec(&out).map_err(|_| "invalid_task")?.len() > 2 * 1024 * 1024 {
        return Err("task_size".into());
    }
    Ok(out)
}
