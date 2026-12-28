//! Coordinates portable backup services inside Rust; Flutter selects paths/options.
use crate::{agent_archive, assistants, backup, preferences, records};
use serde_json::{json, Map, Value};
use std::{
    fs,
    path::{Path, PathBuf},
    sync::{Mutex, OnceLock},
};
static WORKING: OnceLock<Mutex<()>> = OnceLock::new();
fn path<'a>(v: &'a Value, key: &str) -> Result<&'a Path, String> {
    Ok(Path::new(
        v[key]
            .as_str()
            .filter(|s| !s.is_empty())
            .ok_or("backup-path")?,
    ))
}
struct Scratch(PathBuf);
impl Drop for Scratch {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.0);
    }
}
fn scratch(root: &Path) -> Result<Scratch, String> {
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
    let mut random = [0u8; 16];
    getrandom::getrandom(&mut random).map_err(|_| "backup-random")?;
    let directory = root.join(format!(
        "zaskia-restore-{:032x}",
        u128::from_be_bytes(random)
    ));
    let builder = fs::DirBuilder::new();
    #[cfg(unix)]
    let builder = {
        use std::os::unix::fs::DirBuilderExt;
        let mut builder = builder;
        builder.mode(0o700);
        builder
    };
    builder.create(&directory).map_err(|_| "backup-directory")?;
    Ok(Scratch(directory))
}
fn export(v: &Value) -> Result<Value, String> {
    let listed = records::dispatch(&json!({"op":"projects.list","root":path(v,"projectsRoot")?}))?;
    if listed["unreadable"]
        .as_array()
        .is_none_or(|a| !a.is_empty())
    {
        return Err("backup-unreadable-projects".into());
    }
    let projects = listed["projects"]
        .as_array()
        .ok_or("backup-project-invalid")?
        .iter()
        .map(|p| json!({"id":p["id"],"name":p["name"],"data":p["data"],"options":p["options"]}))
        .collect::<Vec<_>>();
    let profiles = assistants::read(path(v, "assistantsPath")?)?;
    let agent = agent_archive::export(path(v, "agentRoot")?)?;
    backup::dispatch(
        &json!({"op":"backups.export","path":path(v,"path")?,"payload":{"format":"ZASKIA-3","projects":projects,"assistants":profiles,"agent":agent,"settings":v["currentSettings"]}}),
    )
}
fn restore(v: &Value) -> Result<Value, String> {
    let scratch = scratch(path(v, "temporaryRoot")?)?;
    let payload = backup::dispatch(
        &json!({"op":"backups.unpack","path":path(v,"path")?,"directory":scratch.0}),
    )?;
    // Validate optional records even when the user elects not to import them.
    let profiles = if payload["format"] != "ZASKIA-1" {
        assistants::validate(&payload["assistants"])?
    } else {
        json!([])
    };
    let agent = if payload["format"] == "ZASKIA-3" {
        Some(agent_archive::validate_archive(&payload["agent"])?)
    } else {
        None
    };
    let projects = payload["projects"]
        .as_array()
        .filter(|p| p.len() <= 1000)
        .ok_or("backup-project-count")?;
    let root = path(v, "projectsRoot")?;
    let mut ids = Map::new();
    ids.insert("standalone".into(), json!("standalone"));
    // Reject duplicate identities before creating any records.
    if payload["format"] == "ZASKIA-3" {
        let mut seen = std::collections::HashSet::new();
        for project in projects {
            let id = project["id"]
                .as_str()
                .filter(|s| *s != "standalone")
                .ok_or("backup-project-id")?;
            if !seen.insert(id) {
                return Err("backup-project-id".into());
            }
        }
    }
    let mut created = Vec::new();
    let mut agent_restore = None;
    let mut settings_saved = false;
    let mut imported_settings = Value::Null;
    let previous_settings = if v["settings"] == true {
        preferences::validate(&v["currentSettings"])?
    } else {
        Value::Null
    };
    let result = (|| {
        for project in projects {
            let restored = backup::dispatch(
                &json!({"op":"backups.project","root":root,"entry":project,"files":payload["files"]}),
            )?;
            let id = restored["id"]
                .as_str()
                .ok_or("backup-project-invalid")?
                .to_string();
            if payload["format"] == "ZASKIA-3" {
                ids.insert(
                    project["id"].as_str().ok_or("backup-project-id")?.into(),
                    json!(id),
                );
            }
            created.push(id);
        }
        if v["settings"] == true {
            let saved = preferences::validate(&payload["settings"])?;
            let mut merged = previous_settings
                .as_object()
                .ok_or("invalid_settings")?
                .clone();
            for (key, value) in saved.as_object().ok_or("invalid_settings")? {
                if ![
                    "modelFolder",
                    "modelFolders",
                    "backupFolder",
                    "backupHours",
                    "lastProject",
                    "lastBackup",
                ]
                .contains(&key.as_str())
                {
                    merged.insert(key.clone(), value.clone());
                }
            }
            imported_settings = preferences::validate(&json!(merged))?;
            preferences::save(path(v, "settingsPath")?, &imported_settings)?;
            settings_saved = true;
        }
        if v["agent"] == true {
            if let Some(agent) = &agent {
                agent_restore = Some(agent_archive::restore(
                    path(v, "agentRoot")?,
                    agent,
                    &json!(ids),
                )?);
            }
        }
        if v["assistants"] == true && profiles.as_array().is_some_and(|p| !p.is_empty()) {
            let file = path(v, "assistantsPath")?;
            let current = assistants::read(file)?;
            let merged = assistants::merge(&current, &profiles)?;
            assistants::save(file, &merged)?;
        }
        Ok::<Value, String>(json!({"created":created.len(),"settings":imported_settings}))
    })();
    if let Err(error) = result {
        let mut failed = false;
        if let Some(agent) = agent_restore {
            failed = agent.rollback().is_err();
        }
        for id in &created {
            if records::dispatch(&json!({"op":"projects.remove","root":root,"id":id})).is_err() {
                failed = true;
            }
        }
        if settings_saved
            && preferences::save(path(v, "settingsPath")?, &previous_settings).is_err()
        {
            failed = true;
        }
        return Err(if failed {
            "backup-rollback-failed".into()
        } else {
            error
        });
    }
    result
}
pub fn dispatch(v: &Value) -> Result<Value, String> {
    if v["op"] == "backupService.schedule" {
        let settings = preferences::validate(&v["settings"])?;
        let now = v["now"].as_i64().ok_or("backup-time")?;
        let hours = settings["backupHours"].as_i64().ok_or("backup-time")?;
        let last = settings["lastBackup"].as_i64().ok_or("backup-time")?;
        let folder = settings["backupFolder"].as_str().ok_or("backup-path")?;
        let due = v["working"] != true
            && hours > 0
            && !folder.is_empty()
            && now.saturating_sub(last) >= hours.saturating_mul(3_600_000);
        return Ok(
            json!({"due":due,"path":if due{json!(Path::new(folder).join(format!("ZASKIA-{now}.zaskia")))}else{Value::Null}}),
        );
    }
    let _guard = WORKING
        .get_or_init(|| Mutex::new(()))
        .try_lock()
        .map_err(|_| "backup-working")?;
    match v["op"].as_str() {
        Some("backupService.export") => export(v),
        Some("backupService.restore") => restore(v),
        _ => Err("unknown_operation".into()),
    }
}
