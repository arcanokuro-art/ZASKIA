//! Workflow data transformations only; never executes a generative request.
use serde_json::{json, Value};
fn substitute(
    value: &Value,
    variables: &serde_json::Map<String, Value>,
    depth: usize,
) -> Result<Value, String> {
    if depth > 64 {
        return Err("workflow_depth".into());
    }
    match value {
        Value::Object(map) => Ok(Value::Object(
            map.iter()
                .map(|(key, value)| Ok((key.clone(), substitute(value, variables, depth + 1)?)))
                .collect::<Result<_, String>>()?,
        )),
        Value::Array(items) => Ok(Value::Array(
            items
                .iter()
                .map(|value| substitute(value, variables, depth + 1))
                .collect::<Result<_, _>>()?,
        )),
        Value::String(text) => {
            let mut text = text.clone();
            for (key, value) in variables {
                let marker = format!("{{{{{key}}}}}");
                if text == marker {
                    return Ok(value.clone());
                }
                let replacement = match value {
                    Value::String(s) => s.clone(),
                    _ => value.to_string(),
                };
                text = text.replace(&marker, &replacement);
                if text.len() > 4_000_000 {
                    return Err("workflow_size".into());
                }
            }
            Ok(json!(text))
        }
        _ => Ok(value.clone()),
    }
}
pub fn dispatch(v: &Value) -> Result<Value, String> {
    match v["op"].as_str() {
        Some("workflow.prepare") => {
            let seed = match v["seed"]
                .as_str()
                .and_then(|s| {
                    let s = s.trim().strip_prefix('+').unwrap_or(s.trim());
                    match s.strip_prefix("0x").or_else(|| s.strip_prefix("0X")) {
                        Some(hex) => i64::from_str_radix(hex, 16).ok(),
                        None => s.parse::<i64>().ok(),
                    }
                })
                .filter(|s| *s >= 0)
            {
                Some(seed) => seed as u64,
                None => {
                    let mut random = [0u8; 4];
                    getrandom::getrandom(&mut random).map_err(|_| "workflow_random")?;
                    u32::from_be_bytes(random) as u64
                }
            };
            let workflow = if v["workflow"].is_null() {
                if v["kind"] != "image" {
                    return Err("workflow_required".into());
                }
                if v["checkpoint"].as_str().is_none_or(|s| s.is_empty()) {
                    return Err("workflow_checkpoint".into());
                }
                let mut request = v.clone();
                request["op"] = json!("mediaProtocol.imageWorkflow");
                request["seed"] = json!(seed);
                request["image"] = v["input"].clone();
                crate::media_protocol::dispatch(&request)?
            } else {
                if v["input"].is_null()
                    && serde_json::to_string(&v["workflow"])
                        .map_err(|_| "workflow_json")?
                        .contains("{{input_image}}")
                {
                    return Err("workflow_input".into());
                }
                let variables = json!({"prompt":v["prompt"],"negative_prompt":v["negative"],"seed":seed,"width":v["width"],"height":v["height"],"steps":v["steps"],"cfg":v["cfg"],"input_image":v["input"].as_str().unwrap_or("")});
                substitute(&v["workflow"], variables.as_object().unwrap(), 0)?
            };
            Ok(json!({"workflow":workflow,"seed":seed}))
        }
        Some("workflow.parse") => {
            let text = v["text"]
                .as_str()
                .filter(|s| s.len() <= 4 * 1024 * 1024)
                .ok_or("workflow_size")?;
            let raw: Value = serde_json::from_str(text).map_err(|_| "workflow_json")?;
            let map = if raw["prompt"].is_object() {
                &raw["prompt"]
            } else {
                &raw
            };
            let nodes = map
                .as_object()
                .filter(|m| !m.is_empty())
                .ok_or("workflow_api")?;
            if nodes
                .values()
                .any(|n| !n.is_object() || !n["class_type"].is_string() || !n["inputs"].is_object())
            {
                return Err("workflow_api".into());
            }
            Ok(map.clone())
        }
        Some("workflow.substitute") => substitute(
            &v["value"],
            v["variables"].as_object().ok_or("workflow_variables")?,
            0,
        ),
        _ => Err("unknown_operation".into()),
    }
}
