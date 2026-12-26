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
