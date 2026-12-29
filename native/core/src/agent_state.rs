//! Agent bookkeeping only. Tool permissions/effects stay in their existing adapters.
use serde_json::{json, Map, Value};

fn strings(value: &Value) -> Result<Map<String, Value>, String> {
    let map = value.as_object().ok_or("agent_state_invalid")?;
    if map.values().any(|value| !value.is_string()) {
        return Err("agent_state_invalid".into());
    }
    Ok(map.clone())
}

fn snapshot(pending: Map<String, Value>, observed: Map<String, Value>) -> Value {
    let mut hashes = Vec::new();
    let mut seen = std::collections::HashSet::new();
    for value in observed.values() {
        if seen.insert(value.as_str().unwrap_or_default()) {
            hashes.push(value.clone());
        }
    }
    json!({"pending":pending,"observed":observed,"observedHashes":hashes,
        "pendingPaths":pending.keys().collect::<Vec<_>>(),"allowFinal":pending.is_empty()})
}

pub fn dispatch(request: &Value) -> Result<Value, String> {
    match request["op"].as_str() {
        Some("agentState.scope") => {
            use sha2::{Digest, Sha256};
            Ok(json!(format!(
                "{:x}",
                Sha256::digest(
                    request["project"]
                        .as_str()
                        .ok_or("agent_state_invalid")?
                        .as_bytes()
                )
            )))
        }
        Some("agentState.initial") => Ok(snapshot(Map::new(), Map::new())),
        Some("agentState.observe") => {
            let mut pending = strings(&request["state"]["pending"])?;
            let mut observed = strings(&request["state"]["observed"])?;
            let tool = request["tool"].as_str().ok_or("agent_state_invalid")?;
            let result = &request["result"];
            if let (Some(path), Some(hash)) = (result["path"].as_str(), result["sha256"].as_str()) {
                if tool == "files.write" && result["verified"] == true {
                    pending.insert(path.into(), json!(hash));
                    // retain preserves insertion order for the next model grammar.
                    observed.retain(|key, _| key != path);
                }
                if tool == "files.read" {
                    observed.insert(path.into(), json!(hash));
                    if pending.get(path).and_then(Value::as_str) == Some(hash) {
                        pending.retain(|key, _| key != path);
                    }
                }
            }
            Ok(snapshot(pending, observed))
        }
        Some("agentState.budget") => {
            let number = |key: &str| {
                request[key]
                    .as_u64()
                    .filter(|n| *n <= i64::MAX as u64)
                    .ok_or("agent-budget")
            };
            let limit = number("limit")?;
            let used = number("used")?
                .checked_add(number("tokens")?)
                .filter(|n| *n <= i64::MAX as u64)
                .ok_or("agent-budget")?;
            Ok(json!({"used":used,"exhausted":used>limit,"remaining":limit as i64-used as i64}))
        }
        Some("agentState.step") => {
            let number = |key: &str| {
                request[key]
                    .as_u64()
                    .filter(|n| *n <= i64::MAX as u64)
                    .ok_or("agent-budget")
            };
            let context = number("context")?;
            let remaining = number("remaining")?;
            let local = number("limit")?
                .checked_sub(number("used")?)
                .ok_or("agent-budget")?;
            let tokens = number("maxTokens")?
                .min(context / if context <= 1024 { 4 } else { 2 })
                .min(1024.min(remaining.min(local) / 2));
            if tokens < 32 {
                return Err("agent-budget".into());
            }
            Ok(json!(tokens))
        }
        _ => Err("unknown_operation".into()),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    fn observe(state: Value, tool: &str, path: &str, hash: &str) -> Value {
        dispatch(&json!({"op":"agentState.observe","state":state,"tool":tool,
            "result":{"path":path,"sha256":hash,"verified":true}}))
        .unwrap()
    }
    #[test]
    fn only_matching_read_clears_each_write_obligation() {
        let mut state = dispatch(&json!({"op":"agentState.initial"})).unwrap();
        state = observe(state, "files.write", "nota.txt", "first");
        assert_eq!(state["allowFinal"], false);
        state = observe(state, "files.read", "nota.txt", "different");
        assert_eq!(state["allowFinal"], false);
        state = observe(state, "files.read", "otro.txt", "first");
        assert_eq!(state["pendingPaths"], json!(["nota.txt"]));
        state = observe(state, "files.read", "nota.txt", "first");
        assert_eq!(state["allowFinal"], true);
        state = observe(state, "files.write", "nota.txt", "second");
        assert_eq!(state["allowFinal"], false);
        assert!(state["observed"].get("nota.txt").is_none());
    }
    #[test]
    fn grammar_order_and_unique_hashes_match_original_insertion_order() {
        let mut state = dispatch(&json!({"op":"agentState.initial"})).unwrap();
        for (path, hash) in [("a", "one"), ("b", "two"), ("c", "three"), ("d", "one")] {
            state = observe(state, "files.read", path, hash);
        }
        state = observe(state, "files.write", "b", "new");
        assert_eq!(state["observedHashes"], json!(["one", "three"]));
        state = observe(state, "files.read", "b", "new");
        assert_eq!(state["observedHashes"], json!(["one", "three", "new"]));
    }
    #[test]
    fn budget_charges_exactly_and_cannot_wrap_or_refund() {
        let request = json!({"op":"agentState.budget","limit":100,"used":90,"tokens":11});
        assert_eq!(
            dispatch(&request).unwrap(),
            json!({"used":101,"remaining":-1,"exhausted":true})
        );
        let mut request = request;
        request["tokens"] = json!(-1);
        assert!(dispatch(&request).is_err());
        request["used"] = json!(i64::MAX);
        request["tokens"] = json!(1);
        assert!(dispatch(&request).is_err());
    }
    #[test]
    fn step_respects_context_and_shared_and_local_budget() {
        let mut request = json!({"op":"agentState.step","context":2048,"remaining":4096,
            "limit":4096,"used":0,"maxTokens":512});
        assert_eq!(dispatch(&request).unwrap(), 512);
        request["context"] = json!(1024);
        assert_eq!(dispatch(&request).unwrap(), 256);
        request["remaining"] = json!(100);
        assert_eq!(dispatch(&request).unwrap(), 50);
        request["used"] = json!(4033);
        assert!(dispatch(&request).is_err());
    }
}
