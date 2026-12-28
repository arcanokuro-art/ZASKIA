//! Download scheduling/state policy and publication. Flutter only adapts DTOs,
//! lifecycle callbacks and progress notifications; transfer IO is separately owned.
use serde_json::{json, Value};
use std::{
    collections::HashSet,
    fs,
    path::{Path, PathBuf},
};
fn id(row: &Value) -> Result<&str, String> {
    row["id"].as_str().ok_or_else(|| "download_state".into())
}
fn rows(v: &Value) -> Result<&Vec<Value>, String> {
    v["rows"]
        .as_array()
        .filter(|r| r.len() <= 2000)
        .ok_or_else(|| "download_count_limit".into())
}
fn progress(received: u64, total: Option<u64>) -> Value {
    match total.filter(|n| *n > 0) {
        None => Value::Null,
        Some(n) => json!((received as f64 / n as f64).clamp(0.0, 1.0)),
    }
}
fn partial(destination: &str) -> PathBuf {
    PathBuf::from(format!("{destination}.part"))
}
fn state(v: &Value) -> Result<Value, String> {
    let mut state = v["state"].clone();
    if !state.is_object() {
        return Err("download_state".into());
    }
    for field in ["finished", "running", "paused", "cancelled"] {
        if !state[field].is_boolean() {
            return Err("download_state".into());
        }
    }
    let mut stop = false;
    let mut delete = false;
    let mut persist = true;
    let mut pump = false;
    let mut notify = true;
    match v["event"].as_str() {
        Some("pause") => {
            if state["finished"] == true || state["cancelled"] == true {
                persist = false;
                notify = false;
            } else {
                persist = state["paused"] != true || state["status"] != "Pausada";
                notify = persist;
                state["paused"] = json!(true);
                state["status"] = json!("Pausada");
                stop = true;
            }
        }
        Some("cancel") => {
            state["cancelled"] = json!(true);
            state["paused"] = json!(false);
            stop = true;
            if state["running"] != true {
                state["finished"] = json!(true);
                state["status"] = json!("Cancelada");
                delete = true;
            }
        }
        Some("resume") => {
            if state["destination"].as_str().is_none_or(str::is_empty) {
                state["error"] = json!("Ruta de descarga no válida.");
                persist = false;
            } else {
                state["paused"] = json!(false);
                state["cancelled"] = json!(false);
                state["finished"] = json!(false);
                state["error"] = json!("");
                state["status"] = json!("En cola");
                pump = true;
            }
        }
        Some("begin") => {
            state["running"] = json!(true);
            state["status"] = json!("Descargando…");
            persist = false;
        }
        Some("complete") => {
            if state["paused"] != true && state["cancelled"] != true {
                state["finished"] = json!(true);
                state["status"] = json!("Guardado");
                state["progress"] = json!(1.0);
                state["total"] = state["received"].clone();
            }
        }
        Some("failed") => {
            if state["paused"] != true && state["cancelled"] != true {
                state["error"] = v["error"].clone();
                state["status"] = json!("Error");
                state["finished"] = json!(true);
            }
        }
        Some("settle") => {
            state["running"] = json!(false);
            state["bytesPerSecond"] = json!(0.0);
            if state["cancelled"] == true {
                state["finished"] = json!(true);
                state["paused"] = json!(false);
                state["status"] = json!("Cancelada");
                delete = true;
            } else if state["paused"] == true {
                state["status"] = json!("Pausada");
            }
            pump = true;
        }
        Some("enqueueReady") => {
            let pause = v["disposed"] == true || v["generation"] != v["initialGeneration"];
            state["paused"] = json!(pause);
            if pause {
                state["status"] = json!("Pausada");
            }
            persist = false;
            pump = true;
        }
        _ => return Err("unknown_operation".into()),
    }
    Ok(
        json!({"state":state,"stop":stop,"delete":delete,"persist":persist,"pump":pump,"notify":notify}),
    )
}
pub fn dispatch(v: &Value) -> Result<Value, String> {
    match v["op"].as_str() {
        Some("downloadQueue.plan") => {
            let rows = rows(v)?;
            match v["action"].as_str() {
                Some("duplicate") => Ok(json!(rows
                    .iter()
                    .any(|row| row["id"] == v["id"] && row["finished"] != true))),
                Some("resume") => {
                    let index = v["index"]
                        .as_u64()
                        .filter(|n| (*n as usize) < rows.len())
                        .ok_or("download_state")? as usize;
                    let row = &rows[index];
                    let duplicate = rows.iter().enumerate().any(|(i, other)| {
                        i != index && other["id"] == row["id"] && other["finished"] != true
                    });
                    Ok(json!(row["running"] != true && !duplicate))
                }
                Some("pick") => {
                    if v["allowNetwork"] != true {
                        return Ok(json!({"pauseAll":true,"index":Value::Null}));
                    }
                    let max = v["maxActive"]
                        .as_u64()
                        .filter(|n| (1..=16).contains(n))
                        .ok_or("download_state")? as usize;
                    let active: Vec<&Value> =
                        rows.iter().filter(|row| row["running"] == true).collect();
                    if active.len() >= max {
                        return Ok(json!({"pauseAll":false,"index":Value::Null}));
                    }
                    let ids: HashSet<&str> =
                        active.iter().map(|row| id(row)).collect::<Result<_, _>>()?;
                    let destinations: HashSet<&str> = active
                        .iter()
                        .filter_map(|row| row["destination"].as_str())
                        .collect();
                    let index = rows.iter().position(|row| {
                        row["running"] != true
                            && row["finished"] != true
                            && row["paused"] != true
                            && row["cancelled"] != true
                            && id(row).is_ok_and(|id| !ids.contains(id))
                            && row["destination"]
                                .as_str()
                                .is_some_and(|dest| !destinations.contains(dest))
                    });
                    Ok(json!({"pauseAll":false,"index":index}))
                }
                _ => Err("unknown_operation".into()),
            }
        }
        Some("downloadQueue.canRemove") => Ok(json!(
            v["state"]["running"] != true && v["state"]["finished"] == true
        )),
        Some("downloadQueue.transition") => state(v),
        Some("downloadQueue.progress") => {
            let n = v["received"]
                .as_u64()
                .filter(|n| *n <= i64::MAX as u64)
                .ok_or("download_size")?;
            let total = v["total"].as_u64();
            let now = v["now"].as_i64().ok_or("download_state")?;
            let prior_time = v["priorTime"].as_i64().ok_or("download_state")?;
            let elapsed = now.saturating_sub(prior_time);
            let notify = elapsed >= 300;
            let prior = v["priorBytes"].as_u64().ok_or("download_size")?;
            Ok(
                json!({"received":n,"total":total,"progress":progress(n,total),"notify":notify,
   "bytesPerSecond":if notify{json!(n.saturating_sub(prior) as f64*1000.0/elapsed as f64)}else{v["bytesPerSecond"].clone()},
   "priorTime":if notify{now}else{prior_time},"priorBytes":if notify{n}else{prior}}),
            )
        }
        Some("downloadQueue.prepare") => {
            let download = crate::private_storage::download(&v["download"])?;
            let repo = download["repo"].as_str().ok_or("download_repo")?;
            let revision = download["revision"].as_str().ok_or("download_revision")?;
            let name = download["metadata"]["rfilename"]
                .as_str()
                .ok_or("download_filename")?;
            let destination = if let Some(root) = v["root"].as_str() {
                let mut destination = std::path::absolute(root)
                    .map_err(|_| "download_destination")?
                    .join(repo.replace('/', "--"))
                    .join(revision);
                destination.extend(name.split('/'));
                destination
            } else {
                std::path::absolute(
                    download["destination"]
                        .as_str()
                        .filter(|s| !s.is_empty())
                        .ok_or("download_destination")?,
                )
                .map_err(|_| "download_destination")?
            };
            let mut url =
                reqwest::Url::parse("https://huggingface.co").map_err(|_| "download_url")?;
            url.path_segments_mut()
                .map_err(|_| "download_url")?
                .extend(repo.split('/'))
                .push("resolve")
                .push(revision)
                .extend(name.split('/'));
            if url.as_str().len() > 16384 {
                return Err("download_filename".into());
            }
            Ok(
                json!({"destination":crate::workspace::display(&destination)?,"url":url.as_str(),
   "expectedSize":download["metadata"].get("size").filter(|v|!v.is_null()).unwrap_or(&download["metadata"]["lfs"]["size"]),
   "sha":download["metadata"]["lfs"]["sha256"],"gguf":name.to_ascii_lowercase().ends_with(".gguf")}),
            )
        }
        Some("downloadQueue.restore") => {
            let rows = v["items"]
                .as_array()
                .filter(|rows| rows.len() <= 2000)
                .ok_or("download_count_limit")?;
            let mut result = Vec::new();
            for row in rows {
                let mut row = crate::private_storage::download(row)?;
                if let Some(destination) = row["destination"].as_str().filter(|s| !s.is_empty()) {
                    row["destination"] = json!(crate::workspace::display(
                        &std::path::absolute(destination).map_err(|_| "download_destination")?
                    )?);
                }
                let finished = row["finished"] == true;
                row["paused"] = json!(!finished);
                row["running"] = json!(false);
                row["cancelled"] = json!(false);
                row["bytesPerSecond"] = json!(0.0);
                if !finished {
                    row["status"] = json!("Pausada");
                }
                if let Some(destination) = row["destination"].as_str().filter(|s| !s.is_empty()) {
                    if let Some(meta) =
                        crate::download_transport::regular_metadata(&partial(destination))?
                    {
                        row["received"] = json!(meta.len().min(i64::MAX as u64));
                    }
                }
                row["progress"] = progress(
                    row["received"].as_u64().ok_or("download_size")?,
                    row["total"].as_u64(),
                );
                result.push(row);
            }
            Ok(json!(result))
        }
        Some("downloadQueue.deletePartial") => {
            let destination = v["destination"].as_str().ok_or("download_destination")?;
            if destination.is_empty() {
                return Ok(json!(false));
            }
            let part = partial(destination);
            if crate::download_transport::regular_metadata(&part)?.is_some() {
                let _guard = crate::workspace::WriteGuard::acquire(
                    part.parent().ok_or("download_destination")?,
                )?;
                let file = crate::download_transport::open_exclusive_read(&part)?;
                fs::remove_file(part).map_err(|_| "transfer_io")?;
                drop(file);
                return Ok(json!(true));
            }
            Ok(json!(false))
        }
        Some("downloadQueue.publish") => {
            let destination = Path::new(
                v["destination"]
                    .as_str()
                    .filter(|s| !s.is_empty())
                    .ok_or("download_destination")?,
            );
            if !destination.is_absolute() {
                return Err("download_destination".into());
            }
            let parent = destination.parent().ok_or("download_destination")?;
            let _guard = crate::workspace::WriteGuard::acquire(parent)?;
            crate::download_transport::regular_metadata(destination)?;
            let part = partial(destination.to_str().ok_or("download_destination")?);
            let file = crate::download_transport::open_file(&part, false, false)?;
            if !v["receipt"].is_object()
                || crate::download_transport::file_stamp(&file)? != v["receipt"]
            {
                return Err("transfer_conflict".into());
            }
            fs::rename(part, destination).map_err(|_| "transfer_io")?;
            drop(file);
            Ok(json!({"received":v["receipt"]["bytes"]}))
        }
        _ => Err("unknown_operation".into()),
    }
}
