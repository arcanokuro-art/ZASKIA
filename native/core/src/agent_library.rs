//! Plain agent instructions and foreground schedules; never executable extensions.
use crate::{persistence, records};
use serde_json::{json, Value};
use std::{
    collections::HashSet,
    hash::{Hash, Hasher},
    path::Path,
    sync::{Mutex, OnceLock},
};
static ACCESS: OnceLock<Mutex<()>> = OnceLock::new();
// Optimistic concurrency stamp, not authentication or a cryptographic digest.
fn stamp(value: &Option<Value>) -> Result<String, String> {
    let text = serde_json::to_vec(value).map_err(|_| "library_schema")?;
    let mut hasher = std::collections::hash_map::DefaultHasher::new();
    text.hash(&mut hasher);
    Ok(format!("{}-{:016x}", text.len(), hasher.finish()))
}
fn length(v: &str) -> usize {
    v.encode_utf16().count()
}
pub fn skill(v: &Value) -> Result<Value, String> {
    let obj = v.as_object().ok_or("skill_schema")?;
    if obj
        .keys()
        .any(|k| !["id", "name", "instructions", "enabled"].contains(&k.as_str()))
    {
        return Err("skill_schema".into());
    }
    let id = v["id"].as_str().ok_or("skill_schema")?;
    let name = v["name"].as_str().ok_or("skill_schema")?;
    let instructions = v["instructions"].as_str().ok_or("skill_schema")?;
    if !v["enabled"].is_boolean()
        || id.is_empty()
        || id.len() > 80
        || !id
            .bytes()
            .all(|c| c.is_ascii_alphanumeric() || c == b'_' || c == b'-')
        || name.trim().is_empty()
        || length(name) > 80
        || length(instructions) > 4000
    {
        return Err("skill_limit".into());
    }
    Ok(v.clone())
}
pub fn schedule(v: &Value) -> Result<Value, String> {
    for k in ["id", "project", "goal"] {
        if !v[k].is_string() {
            return Err("schedule_schema".into());
        }
    }
    let repeat = v["repeatMinutes"].as_u64().ok_or("schedule_limit")?;
    if v["due"].as_i64().is_none_or(|n| n < 0)
        || !v["enabled"].is_boolean()
        || v["goal"].as_str().unwrap().trim().is_empty()
        || length(v["goal"].as_str().unwrap()) > 4000
        || repeat != 0 && !(15..=10080).contains(&repeat)
    {
        return Err("schedule_limit".into());
    }
    Ok(v.clone())
}
fn validate_endpoint(value: &str) -> Result<(), String> {
    if value.is_empty() {
        return Ok(());
    }
    let value = value.trim();
    if value.bytes().any(|b| b.is_ascii_control() || b == b'\\') || value.contains(['?', '#', '@'])
    {
        return Err("mcp_loopback_required".into());
    }
    let rest = value
        .strip_prefix("http://")
        .ok_or("mcp_loopback_required")?;
    let authority = rest.split('/').next().unwrap_or("");
    let port = if authority == "127.0.0.1" || authority == "[::1]" {
        None
    } else if let Some(p) = authority.strip_prefix("127.0.0.1:") {
        Some(p)
    } else if let Some(p) = authority.strip_prefix("[::1]:") {
        Some(p)
    } else {
        return Err("mcp_loopback_required".into());
    };
    if let Some(p) = port {
        if p.is_empty() || !p.bytes().all(|b| b.is_ascii_digit()) || p.parse::<u16>().is_err() {
            return Err("mcp_loopback_required".into());
        }
    }
    Ok(())
}
pub fn validate(v: &Value) -> Result<Value, String> {
    if v["version"] != 1 {
        return Err("library_version".into());
    }
    let skills = v["skills"].as_array().ok_or("library_schema")?;
    let schedules = if v["schedules"].is_null() {
        Vec::new()
    } else {
        v["schedules"].as_array().ok_or("library_schema")?.clone()
    };
    let memory = if v["memory"].is_null() {
        serde_json::Map::new()
    } else {
        v["memory"].as_object().ok_or("library_schema")?.clone()
    };
    let endpoint = if v["mcpEndpoint"].is_null() {
        ""
    } else {
        v["mcpEndpoint"].as_str().ok_or("library_schema")?
    };
    if skills.len() > 100
        || schedules.len() > 100
        || memory.len() > 100
        || length(endpoint) > 2048
        || memory
            .values()
            .any(|s| s.as_str().is_none_or(|s| length(s) > 4000))
    {
        return Err("library_limit".into());
    }
    validate_endpoint(endpoint)?;
    let mut ids = HashSet::new();
    for s in skills {
        skill(s)?;
        if !ids.insert(s["id"].as_str().unwrap()) {
            return Err("library_duplicate_skill".into());
        }
    }
    for s in &schedules {
        schedule(s)?;
    }
    let out = json!({"version":1,"skills":skills,"schedules":schedules,"memory":memory,"mcpEndpoint":endpoint});
    if serde_json::to_vec(&out)
        .map_err(|_| "library_schema")?
        .len()
        > 2 * 1024 * 1024
    {
        return Err("library_limit".into());
    }
    Ok(out)
}
pub fn dispatch(v: &Value) -> Result<Value, String> {
    let op = v["op"].as_str().ok_or("missing_op")?;
    // Pure validation/schedule calls must not wait for a filesystem write on the UI thread.
    let _guard = if matches!(
        op,
        "agentLibrary.read"
            | "agentLibrary.save"
            | "agentLibrary.checkpoint"
            | "agentLibrary.compareSave"
    ) {
        Some(
            ACCESS
                .get_or_init(|| Mutex::new(()))
                .lock()
                .map_err(|_| "library_lock_failed")?,
        )
    } else {
        None
    };
    match op {
        "agentLibrary.checkpoint" => {
            let data = persistence::read(Path::new(v["path"].as_str().ok_or("missing_path")?))?;
            if let Some(ref data) = data {
                validate(data)?;
            }
            Ok(json!({"library":data,"stamp":stamp(&data)?}))
        }
        "agentLibrary.compareSave" => {
            let path = Path::new(v["path"].as_str().ok_or("missing_path")?);
            let current = persistence::read(path)?;
            if v["stamp"].as_str() != Some(stamp(&current)?.as_str()) {
                return Err("library_changed".into());
            }
            let replacement = if v["library"].is_null() {
                None
            } else {
                Some(validate(&v["library"])?)
            };
            if let Some(ref data) = replacement {
                persistence::write(path, data)?;
            } else if current.is_some() {
                std::fs::remove_file(path).map_err(|_| "library_remove_failed")?;
            }
            Ok(json!({"stamp":stamp(&replacement)?}))
        }
        "agentLibrary.skill" => skill(&v["skill"]),
        "agentLibrary.schedule" => schedule(&v["schedule"]),
        "agentLibrary.validate" => validate(&v["library"]),
        "agentLibrary.read" => {
            let data = persistence::read(Path::new(v["path"].as_str().ok_or("missing_path")?))?;
            data.map_or(Ok(Value::Null), |d| validate(&d))
        }
        "agentLibrary.save" => {
            let data = validate(&v["library"])?;
            // The UI bridge additionally validates loopback HTTP MCP routing before saving.
            persistence::write(Path::new(v["path"].as_str().ok_or("missing_path")?), &data)?;
            Ok(json!(true))
        }
        "agentLibrary.importSkill" => {
            let text = v["text"].as_str().ok_or("skill_schema")?;
            if length(text) > 16000 {
                return Err("skill_limit".into());
            }
            let data: Value = serde_json::from_str(text).map_err(|_| "skill_json")?;
            if data["format"] != "ZASKIA-SKILL-1" {
                return Err("skill_format".into());
            }
            let mut s = skill(&data["skill"])?;
            s["id"] = json!(records::task_id()?);
            s["enabled"] = json!(false);
            Ok(s)
        }
        "agentLibrary.takeDue" => {
            let mut data = validate(&v["library"])?;
            let project = v["project"].as_str().ok_or("missing_project")?;
            let now = v["now"]
                .as_i64()
                .filter(|n| *n >= 0)
                .ok_or("invalid_time")? as u64;
            let mut due = Vec::new();
            for s in data["schedules"].as_array_mut().unwrap() {
                if s["enabled"] == true
                    && s["project"] == project
                    && s["due"].as_u64().unwrap() <= now
                {
                    let repeat = s["repeatMinutes"].as_u64().unwrap();
                    if repeat == 0 {
                        s["enabled"] = json!(false);
                    } else {
                        s["due"] = json!(now
                            .checked_add(repeat * 60000)
                            .filter(|n| *n <= i64::MAX as u64)
                            .ok_or("invalid_time")?);
                    }
                    due.push(s.clone());
                    break;
                }
            }
            Ok(json!({"library":data,"due":due}))
        }
        _ => Err("unknown_library_operation".into()),
    }
}
