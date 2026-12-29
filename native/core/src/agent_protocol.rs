//! Fail-closed protocol parsing/argument validation. This never grants a tool
//! permission or executes a tool; approval and workspace isolation remain separate.
use serde_json::{json, Value};
pub fn decision(text: &str) -> Result<Value, String> {
    let mut raw = text.trim_matches(|c: char| c.is_whitespace() || c == '\u{feff}');
    if raw.starts_with("```json\n") && raw.ends_with("```") {
        raw = raw[8..raw.len() - 3].trim_matches(|c: char| c.is_whitespace() || c == '\u{feff}');
    }
    let value: Value = serde_json::from_str(raw).map_err(|_| "decision-json")?;
    let obj = value.as_object().ok_or("decision-object")?;
    match value["type"].as_str() {
        Some("final") => {
            let answer = value["answer"].as_str().ok_or("decision-final")?;
            let trimmed = answer.trim_matches(|c: char| c.is_whitespace() || c == '\u{feff}');
            if obj.keys().any(|k| !matches!(k.as_str(), "type" | "answer"))
                || trimmed.is_empty()
                || !answer
                    .encode_utf16()
                    .any(|c| c >= 0x00c0 || (c <= 127 && (c as u8).is_ascii_alphanumeric()))
            {
                return Err("decision-final".into());
            }
        }
        Some("tool") => {
            if obj
                .keys()
                .any(|k| !matches!(k.as_str(), "type" | "tool" | "arguments" | "reason"))
                || !value["tool"].is_string()
                || !value["arguments"].is_object()
                || !value["reason"].is_string()
            {
                return Err("decision-tool".into());
            }
        }
        _ => return Err("decision-kind".into()),
    }
    Ok(value)
}
fn bound(schema: &Value, key: &str, default: u64) -> Result<u64, String> {
    match schema.get(key) {
        None | Some(Value::Null) => Ok(default),
        Some(v) => v.as_u64().ok_or_else(|| format!("schema-{key}")),
    }
}
pub fn validate(value: &Value, schema: &Value, depth: u64) -> Result<(), String> {
    if depth > 8 {
        return Err("schema-depth".into());
    }
    let map = schema.as_object().ok_or("schema-type")?;
    if map.keys().any(|k| {
        !matches!(
            k.as_str(),
            "type"
                | "properties"
                | "required"
                | "additionalProperties"
                | "items"
                | "enum"
                | "maxLength"
                | "minimum"
                | "maximum"
                | "maxItems"
                | "description"
        )
    }) {
        return Err("schema-unsupported".into());
    }
    let valid = match schema["type"].as_str() {
        Some("object") => value.is_object(),
        Some("string") => value.is_string(),
        Some("integer") => value.is_i64() || value.is_u64(),
        Some("number") => value.is_number(),
        Some("boolean") => value.is_boolean(),
        Some("array") => value.is_array(),
        _ => false,
    };
    if !valid {
        return Err("schema-type".into());
    }
    if let Some(items) = schema["enum"].as_array() {
        if value.is_object() || value.is_array() || !items.contains(value) {
            return Err("schema-enum".into());
        }
    }
    if let Some(s) = value.as_str() {
        if s.encode_utf16().count() as u64 > bound(schema, "maxLength", 65536)? {
            return Err("schema-length".into());
        }
    }
    if value.is_number() {
        let integer = |v: &Value| {
            v.as_i64()
                .map(i128::from)
                .or_else(|| v.as_u64().map(i128::from))
        };
        let compare = |bound: &Value| -> Result<std::cmp::Ordering, String> {
            if let (Some(a), Some(b)) = (integer(value), integer(bound)) {
                return Ok(a.cmp(&b));
            }
            value
                .as_f64()
                .and_then(|n| bound.as_f64().and_then(|b| n.partial_cmp(&b)))
                .ok_or_else(|| "schema-range".into())
        };
        if let Some(min) = schema.get("minimum").filter(|v| !v.is_null()) {
            if compare(min)? == std::cmp::Ordering::Less {
                return Err("schema-range".into());
            }
        }
        if let Some(max) = schema.get("maximum").filter(|v| !v.is_null()) {
            if compare(max)? == std::cmp::Ordering::Greater {
                return Err("schema-range".into());
            }
        }
    }
    if let Some(items) = value.as_array() {
        if items.len() as u64 > bound(schema, "maxItems", 100)? || !schema["items"].is_object() {
            return Err("schema-items".into());
        }
        for item in items {
            validate(item, &schema["items"], depth + 1)?;
        }
    }
    if let Some(obj) = value.as_object() {
        let empty = serde_json::Map::new();
        let properties = if schema["properties"].is_null() {
            &empty
        } else {
            schema["properties"].as_object().ok_or("schema-type")?
        };
        if !schema["required"].is_null() {
            for k in schema["required"].as_array().ok_or("schema-required")? {
                if !obj.contains_key(k.as_str().ok_or("schema-required")?) {
                    return Err("schema-required".into());
                }
            }
        }
        for (k, v) in obj {
            if let Some(s) = properties.get(k) {
                validate(v, s, depth + 1)?;
            } else if schema["additionalProperties"] != true {
                return Err("schema-extra".into());
            }
        }
    }
    Ok(())
}
pub fn dispatch(v: &Value) -> Result<Value, String> {
    validate(&v["value"], &v["schema"], v["depth"].as_u64().unwrap_or(0))?;
    Ok(json!(true))
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn cannot_hide_commands_in_decisions() {
        for text in [
            "rm -rf /",
            r#"{"type":"tool","tool":"files.write","arguments":{},"reason":"x","command":"rm"}"#,
            r#"{"type":"final","answer":"..."}"#,
            r#"{"type":"final","answer":"\ufeff"}"#,
        ] {
            assert!(decision(text).is_err());
        }
        assert!(decision(r#"{"type":"final","answer":"Listo 日本語"}"#).is_ok());
    }
    #[test]
    fn schema_rejects_extra_and_unknown_constraints() {
        let schema = json!({"type":"object","properties":{"path":{"type":"string","maxLength":8}},"required":["path"],"additionalProperties":false});
        for v in [
            json!({}),
            json!({"path":"x","command":"sh"}),
            json!({"path":"too long path"}),
            json!({"path":32}),
        ] {
            assert!(validate(&v, &schema, 0).is_err());
        }
        assert!(validate(&json!({"path":"x"}), &schema, 0).is_ok());
        assert!(validate(&json!("x"), &json!({"type":"string","pattern":".*"}), 0).is_err());
    }
}
