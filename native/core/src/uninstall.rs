//! Confirmed app-data cleanup. Only the internal UI calls this service;
//! no dispatch is exposed in the agent's tool registry.
use serde_json::{json, Value};
use std::{
    collections::BTreeSet,
    fs,
    path::{Path, PathBuf},
};
fn linked(m: &fs::Metadata) -> bool {
    #[cfg(windows)]
    {
        use std::os::windows::fs::MetadataExt;
        if m.file_attributes() & 0x400 != 0 {
            return true;
        }
    }
    m.file_type().is_symlink()
}
fn metadata(path: &Path) -> Result<Option<fs::Metadata>, String> {
    match fs::symlink_metadata(path) {
        Ok(m) => Ok(Some(m)),
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(None),
        Err(_) => Err("uninstall_io".into()),
    }
}
fn paths(v: &Value, key: &str) -> Result<Vec<PathBuf>, String> {
    let items = v[key]
        .as_array()
        .filter(|a| a.len() <= 200)
        .ok_or("uninstall_roots")?;
    items
        .iter()
        .map(|p| {
            p.as_str()
                .filter(|s| !s.is_empty())
                .map(PathBuf::from)
                .ok_or("uninstall_roots".into())
        })
        .collect()
}
fn children(root: &Path) -> Result<Vec<PathBuf>, String> {
    let mut paths = Vec::new();
    for entry in fs::read_dir(root).map_err(|_| "uninstall_io")? {
        if paths.len() >= 20000 {
            return Err("uninstall_count".into());
        }
        paths.push(entry.map_err(|_| "uninstall_io")?.path());
    }
    Ok(paths)
}
fn directory(path: &Path) -> Result<bool, String> {
    Ok(metadata(path)?.is_some_and(|m| m.is_dir() && !linked(&m)))
}
fn named(path: &Path) -> &str {
    path.file_name().and_then(|s| s.to_str()).unwrap_or("")
}
fn alnum(s: &str) -> bool {
    !s.is_empty() && s.bytes().all(|b| b.is_ascii_alphanumeric())
}
fn revision(s: &str) -> bool {
    s.len() == 40 && s.bytes().all(|b| b.is_ascii_hexdigit())
}
fn repository(s: &str) -> bool {
    let Some((a, b)) = s.split_once("--") else {
        return false;
    };
    let part = |s: &str| {
        !s.is_empty()
            && s.bytes()
                .all(|b| b.is_ascii_alphanumeric() || b"_.-".contains(&b))
    };
    part(a) && part(b)
}
fn backup(s: &str) -> bool {
    s.strip_prefix("ZASKIA-")
        .and_then(|s| s.strip_suffix(".tmp").unwrap_or(s).strip_suffix(".zaskia"))
        .is_some_and(|s| !s.is_empty() && s.bytes().all(|b| b.is_ascii_digit()))
}
fn stamp(path: &Path) -> Result<Value, String> {
    let m = metadata(path)?.ok_or("uninstall_changed")?;
    if linked(&m) {
        return Err("uninstall_changed".into());
    }
    if m.is_dir() {
        Ok(json!({"directory":crate::workspace::identity(path)?}))
    } else if m.is_file() {
        let file = crate::download_transport::open_file(path, false, false)?;
        Ok(json!({"file":crate::download_transport::file_stamp(&file)?}))
    } else {
        Err("uninstall_changed".into())
    }
}
fn snapshot(path: &Path) -> Result<Value, String> {
    let mut parents = Vec::new();
    for parent in path.ancestors().skip(1) {
        parents.push(json!({"path":crate::workspace::display(parent)?,"identity":crate::workspace::identity(parent)?}));
    }
    Ok(json!({"path":crate::workspace::display(path)?,"stamp":stamp(path)?,"parents":parents}))
}
fn discover(v: &Value) -> Result<Value, String> {
    let mut selected = BTreeSet::new();
    let home = v["home"]
        .as_str()
        .filter(|s| !s.is_empty())
        .and_then(|s| fs::canonicalize(s).ok());
    for path in paths(v, "privateRoots")? {
        if !path.is_absolute() {
            return Err("uninstall_root".into());
        }
        if path.parent().is_none() {
            return Err("uninstall_shared_root".into());
        }
        if metadata(&path)?.is_some_and(|m| linked(&m)) {
            return Err("uninstall_link".into());
        }
        if metadata(&path)?.is_none() {
            continue;
        }
        let path = fs::canonicalize(path).map_err(|_| "uninstall_io")?;
        if path.parent().is_none() || home.as_ref() == Some(&path) {
            return Err("uninstall_shared_root".into());
        }
        selected.insert(path);
    }
    for root in paths(v, "modelRoots")? {
        if !directory(&root)? {
            continue;
        }
        let root = fs::canonicalize(root).map_err(|_| "uninstall_io")?;
        for entry in children(&root)? {
            if !directory(&entry)? {
                continue;
            }
            if named(&entry) == "imports" {
                for child in children(&entry)? {
                    if directory(&child)? && named(&child).strip_prefix("model-").is_some_and(alnum)
                    {
                        selected.insert(child);
                    }
                }
            } else if repository(named(&entry)) {
                for child in children(&entry)? {
                    if directory(&child)? && revision(named(&child)) {
                        selected.insert(child);
                    }
                }
            }
        }
    }
    for root in paths(v, "backupRoots")? {
        if !directory(&root)? {
            continue;
        }
        let root = fs::canonicalize(root).map_err(|_| "uninstall_io")?;
        for entry in children(&root)? {
            let Some(m) = metadata(&entry)? else { continue };
            if linked(&m) {
                continue;
            }
            if m.is_file() && backup(named(&entry)) {
                selected.insert(entry);
                continue;
            }
            if m.is_dir()
                && named(&entry)
                    .strip_prefix(".zaskia-backup-")
                    .is_some_and(alnum)
            {
                let children = children(&entry)?;
                if children.is_empty()
                    || children.len() == 1
                        && named(&children[0]) == "archive"
                        && metadata(&children[0])?.is_some_and(|m| m.is_file() && !linked(&m))
                {
                    selected.insert(entry);
                }
            }
        }
    }
    let roots: Vec<_> = selected
        .iter()
        .filter(|p| {
            !selected
                .iter()
                .any(|other| *p != other && p.starts_with(other))
        })
        .collect();
    if roots.len() > 20000 {
        return Err("uninstall_count".into());
    }
    let entries = roots
        .iter()
        .map(|p| snapshot(p))
        .collect::<Result<Vec<_>, _>>()?;
    Ok(
        json!({"paths":roots.iter().map(|p|crate::workspace::display(p)).collect::<Result<Vec<_>,_>>()?,"entries":entries}),
    )
}
fn validate(entry: &Value) -> Result<Option<PathBuf>, String> {
    let path = PathBuf::from(entry["path"].as_str().ok_or("uninstall_plan")?);
    if !path.is_absolute() || path.parent().is_none() {
        return Err("uninstall_plan".into());
    }
    // Check ancestors even if the selected target has vanished: a replacement
    // link could otherwise hide the changed location or reach a different tree.
    for parent in entry["parents"].as_array().ok_or("uninstall_plan")? {
        let p = Path::new(parent["path"].as_str().ok_or("uninstall_plan")?);
        if metadata(p)?.is_none() {
            continue;
        }
        if json!(crate::workspace::identity(p).map_err(|_| "uninstall_changed")?)
            != parent["identity"]
        {
            return Err("uninstall_changed".into());
        }
    }
    if metadata(&path)?.is_none() {
        return Ok(None);
    }
    if stamp(&path)? != entry["stamp"] {
        return Err("uninstall_changed".into());
    }
    Ok(Some(path))
}
pub fn dispatch(v: &Value) -> Result<Value, String> {
    match v["op"].as_str() {
        Some("uninstall.discover") => discover(v),
        Some("uninstall.erase") => {
            let entries = v["plan"]["entries"]
                .as_array()
                .filter(|a| a.len() <= 20000)
                .ok_or("uninstall_plan")?;
            for entry in entries {
                validate(entry)?;
            }
            for entry in entries {
                if let Some(path) = validate(entry)? {
                    if entry["stamp"]["directory"].is_string() {
                        fs::remove_dir_all(path).map_err(|_| "uninstall_io")?;
                    } else {
                        fs::remove_file(path).map_err(|_| "uninstall_io")?;
                    }
                }
            }
            Ok(json!({"erased":true}))
        }
        _ => Err("unknown_operation".into()),
    }
}
