//! MCP protocol policy. Network and UI adapters cannot expand capabilities.
use serde_json::{json, Value};
fn name(text: &str, property: bool) -> bool {
    let b = text.as_bytes();
    !b.is_empty()
        && b.len() <= 64
        && (!property || b[0].is_ascii_alphabetic() || b[0] == b'_')
        && b.iter()
            .all(|c| c.is_ascii_alphanumeric() || b"_-".contains(c) || (!property && *c == b'.'))
}
fn supported(v: &Value, depth: usize) -> bool {
    let Some(map) = v.as_object() else {
        return false;
    };
    if depth > 8
        || map.keys().any(|k| {
            ![
                "type",
                "properties",
                "required",
                "additionalProperties",
                "items",
                "enum",
                "maxLength",
                "minimum",
                "maximum",
                "maxItems",
                "description",
            ]
            .contains(&k.as_str())
        })
    {
        return false;
    }
    if !matches!(
        v["type"].as_str(),
        Some("object" | "string" | "integer" | "number" | "boolean" | "array")
    ) {
        return false;
    }
    if v["type"] == "array" && !supported(&v["items"], depth + 1) {
        return false;
    }
    if let Some(required) = v.get("required").filter(|v| !v.is_null()) {
        let Some(required) = required.as_array() else {
            return false;
        };
        if required.iter().any(|k| {
            k.as_str().is_none_or(|k| {
                v["properties"]
                    .as_object()
                    .is_none_or(|p| !p.contains_key(k))
            })
        }) {
            return false;
        }
    }
    if let Some(properties) = v["properties"].as_object() {
        if properties
            .iter()
            .any(|(k, v)| !name(k, true) || !supported(v, depth + 1))
        {
            return false;
        }
    }
    true
}
pub fn dispatch(v: &Value) -> Result<Value, String> {
    match v["op"].as_str() {
        Some("mcp.endpoint") => {
            let text = v["address"].as_str().ok_or("mcp-loopback-only")?.trim();
            let url = reqwest::Url::parse(text).map_err(|_| "mcp-loopback-only")?;
            if url.scheme() != "http"
                || !matches!(url.host_str(), Some("127.0.0.1" | "[::1]" | "::1"))
                || !url.username().is_empty()
                || url.password().is_some()
                || url.query().is_some()
                || url.fragment().is_some()
            {
                return Err("mcp-loopback-only".into());
            }
            // Check the written authority too: URL parsing must not normalize alternate
            // numeric IP spellings into an implicitly accepted endpoint.
            let authority = text
                .strip_prefix("http://")
                .ok_or("mcp-loopback-only")?
                .split('/')
                .next()
                .unwrap_or("");
            if !(authority == "127.0.0.1"
                || authority.starts_with("127.0.0.1:")
                || authority == "[::1]"
                || authority.starts_with("[::1]:"))
            {
                return Err("mcp-loopback-only".into());
            }
            Ok(json!(text))
        }
        Some("mcp.result") => {
            let data = &v["data"];
            if data["jsonrpc"] != "2.0"
                || data["id"] != v["id"]
                || data.get("error").is_some()
                || !data["result"].is_object()
            {
                return Err("mcp-rpc".into());
            }
            Ok(data["result"].clone())
        }
        Some("mcp.initialized") => {
            let result = &v["result"];
            if result["protocolVersion"] != "2025-11-25"
                || result["capabilities"]["tools"].is_null()
            {
                return Err("mcp-capabilities".into());
            }
            Ok(json!(true))
        }
        Some("mcp.catalog") => {
            let tools = match v["result"].get("tools") {
                None | Some(Value::Null) => return Ok(json!([])),
                Some(value) => value.as_array().ok_or("mcp-tools")?,
            };
            let selected: Vec<Value> = tools
                .iter()
                .take(12)
                .filter(|tool| {
                    tool["name"].as_str().is_some_and(|s| name(s, false))
                        && tool["inputSchema"]["type"] == "object"
                        && supported(&tool["inputSchema"], 0)
                })
                .map(|tool| json!({"name":tool["name"],"schema":tool["inputSchema"]}))
                .collect();
            Ok(json!(selected))
        }
        Some("mcp.supported") => Ok(json!(supported(&v["schema"], 0))),
        Some("mcp.toolName") => Ok(json!(v["name"].as_str().is_some_and(|s| name(s, false)))),
        _ => Err("unknown_operation".into()),
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn endpoint_never_expands_to_lan_dns_or_credentials() {
        for address in [
            "http://localhost:1",
            "http://127.1:1",
            "http://2130706433:1",
            "http://127.0.0.1.evil:1",
            "http://u@127.0.0.1:1",
            "http://192.168.1.1:1",
        ] {
            assert!(dispatch(&json!({"op":"mcp.endpoint","address":address})).is_err());
        }
        for address in ["http://127.0.0.1:1/mcp", "http://[::1]:1/mcp"] {
            assert!(dispatch(&json!({"op":"mcp.endpoint","address":address})).is_ok());
        }
    }
    #[test]
    fn requests_and_errors_are_never_accepted_as_results() {
        for data in [
            json!({"jsonrpc":"2.0","id":2,"result":{}}),
            json!({"jsonrpc":"2.0","id":1,"error":{},"result":{}}),
        ] {
            assert!(dispatch(&json!({"op":"mcp.result","data":data,"id":1})).is_err());
        }
    }
}
