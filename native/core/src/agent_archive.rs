//! Portable agent data. Restoring records never restores authority or workspaces.
use crate::{agent_library, records};
use serde_json::{json, Value};
pub fn defaults() -> Value {
    json!({"version":1,"skills":[],"schedules":[],"memory":{},"mcpEndpoint":""})
}
fn mapped<'a>(v: &'a Value, project: &str) -> Option<&'a str> {
    v[project].as_str()
}
pub fn dispatch(v: &Value) -> Result<Value, String> {
    match v["op"].as_str().ok_or("missing_op")? {
        "agentArchive.library" => {
            let mut out = agent_library::validate(&v["existing"])?;
            let incoming = agent_library::validate(&v["incoming"])?;
            if incoming["mcpEndpoint"] != "" {
                return Err("archive_mcp_forbidden".into());
            }
            let projects = v["projects"].as_object().ok_or("archive_projects")?;
            for id in projects.values() {
                records::component(id.as_str().ok_or("archive_projects")?)?;
            }
            for skill in incoming["skills"].as_array().unwrap() {
                if out["skills"].as_array().unwrap().iter().any(|s| {
                    s["name"] == skill["name"] && s["instructions"] == skill["instructions"]
                }) {
                    continue;
                }
                let mut s = skill.clone();
                s["id"] = json!(records::task_id()?);
                s["enabled"] = json!(false);
                out["skills"].as_array_mut().unwrap().push(s);
            }
            for schedule in incoming["schedules"].as_array().unwrap() {
                let Some(project) = mapped(&v["projects"], schedule["project"].as_str().unwrap())
                else {
                    continue;
                };
                let mut s = schedule.clone();
                s["id"] = json!(records::task_id()?);
                s["project"] = json!(project);
                s["enabled"] = json!(false);
                out["schedules"].as_array_mut().unwrap().push(s);
            }
            for (k, value) in incoming["memory"].as_object().unwrap() {
                out["memory"]
                    .as_object_mut()
                    .unwrap()
                    .entry(k.clone())
                    .or_insert_with(|| value.clone());
            }
            agent_library::validate(&out)
        }
        "agentArchive.task" => {
            let mut task = records::task(&v["task"])?;
            let Some(project) = mapped(&v["projects"], task["project"].as_str().unwrap()) else {
                return Ok(Value::Null);
            };
            records::component(project)?;
            task["id"] = json!(records::task_id()?);
            task["project"] = json!(project);
            task["workspace"] = json!("");
            if matches!(
                task["status"].as_str(),
                Some("ready" | "running" | "approval")
            ) {
                task["status"] = json!("interrupted");
            }
            records::task(&task)
        }
        "agentArchive.validateTask" => records::task(&v["task"]),
        _ => Err("unknown_archive_operation".into()),
    }
}

/// Portable data only: authority, MCP connections and workspace grants never travel.
pub fn export(root: &std::path::Path) -> Result<Value, String> {
    let path = root.join("library.json");
    let mut library = agent_library::dispatch(&json!({"op":"agentLibrary.read","path":path}))?;
    if library.is_null() {
        library = defaults();
    }
    library["mcpEndpoint"] = json!("");
    let tasks = records::dispatch(&json!({"op":"tasks.export","root":root.join("tasks")}))?;
    Ok(json!({"format":"ZASKIA-AGENT-1","library":library,"tasks":tasks}))
}
pub fn validate_archive(raw: &Value) -> Result<Value, String> {
    if raw["format"] != "ZASKIA-AGENT-1" || raw["tasks"].as_array().is_none_or(|a| a.len() > 1000) {
        return Err("archive_agent_invalid".into());
    }
    let library = agent_library::validate(&raw["library"])?;
    if library["mcpEndpoint"] != "" {
        return Err("archive_mcp_forbidden".into());
    }
    let tasks = raw["tasks"]
        .as_array()
        .ok_or("archive_agent_invalid")?
        .iter()
        .map(records::task)
        .collect::<Result<Vec<_>, _>>()?;
    Ok(json!({"library":library,"tasks":tasks}))
}
pub struct Restore {
    root: std::path::PathBuf,
    previous: Value,
    stamp: Option<String>,
    created: Vec<String>,
}
impl Restore {
    pub fn rollback(&self) -> Result<(), String> {
        let mut failed = false;
        if let Some(stamp) = &self.stamp {
            failed=agent_library::dispatch(&json!({"op":"agentLibrary.compareSave","path":self.root.join("library.json"),"stamp":stamp,"library":self.previous})).is_err();
        }
        for id in &self.created {
            if records::dispatch(
                &json!({"op":"tasks.remove","root":self.root.join("tasks"),"id":id}),
            )
            .is_err()
            {
                failed = true;
            }
        }
        if failed {
            Err("backup-rollback-failed".into())
        } else {
            Ok(())
        }
    }
}
pub fn restore(root: &std::path::Path, data: &Value, projects: &Value) -> Result<Restore, String> {
    let path = root.join("library.json");
    let before = agent_library::dispatch(&json!({"op":"agentLibrary.checkpoint","path":path}))?;
    let existing = if before["library"].is_null() {
        defaults()
    } else {
        before["library"].clone()
    };
    let library = dispatch(
        &json!({"op":"agentArchive.library","existing":existing,"incoming":data["library"],"projects":projects}),
    )?;
    let mut result = Restore {
        root: root.to_path_buf(),
        previous: before["library"].clone(),
        stamp: None,
        created: Vec::new(),
    };
    let operation = (|| {
        for task in data["tasks"].as_array().ok_or("archive_agent_invalid")? {
            let mapped =
                dispatch(&json!({"op":"agentArchive.task","task":task,"projects":projects}))?;
            if mapped.is_null() {
                continue;
            }
            records::dispatch(&json!({"op":"tasks.save","root":root.join("tasks"),"task":mapped}))?;
            result
                .created
                .push(mapped["id"].as_str().ok_or("archive_agent_invalid")?.into());
        }
        let saved = agent_library::dispatch(
            &json!({"op":"agentLibrary.compareSave","path":path,"stamp":before["stamp"],"library":library}),
        )?;
        result.stamp = Some(
            saved["stamp"]
                .as_str()
                .ok_or("archive_agent_invalid")?
                .into(),
        );
        Ok::<(), String>(())
    })();
    if let Err(error) = operation {
        result.rollback()?;
        return Err(error);
    }
    Ok(result)
}
