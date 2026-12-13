use serde_json::{json, Value};

pub fn cost(text: &str) -> usize {
    text.len().div_ceil(2) + 16
}
pub fn build(v: &Value) -> Result<Value, String> {
    let context = v["context"]
        .as_u64()
        .filter(|n| (128..=1_048_576).contains(n))
        .ok_or("invalid_context")? as usize;
    let tokens = v["maxTokens"].as_u64().ok_or("invalid_max_tokens")? as usize;
    let max_turns = v["maxTurns"]
        .as_u64()
        .filter(|n| *n <= 10000)
        .ok_or("invalid_max_turns")? as usize;
    let turns = v["turns"]
        .as_array()
        .filter(|t| t.len() <= 10000)
        .ok_or("invalid_turns")?;
    let system = v["system"].as_str().ok_or("invalid_system")?;
    let budget = context - tokens.clamp(1, context / 2) - 64;
    let mut used = if system.is_empty() { 0 } else { cost(system) };
    let mut selected = Vec::new();
    // Reject an oversized system even when there are no turns.
    if used > budget {
        return Err("context_exceeded".into());
    }
    for turn in turns.iter().rev().take(max_turns) {
        let user = turn["user"].as_str().unwrap_or("");
        let assistant = turn["assistant"].as_str().unwrap_or("");
        let size = cost(user)
            + if assistant.is_empty() {
                0
            } else {
                cost(assistant)
            };
        if used + size > budget {
            if selected.is_empty() {
                return Err("context_exceeded".into());
            }
            break;
        }
        used += size;
        selected.push((user, assistant));
    }
    let omitted = turns.len() - selected.len();
    let mut messages = Vec::new();
    if !system.is_empty() {
        messages.push(json!({"role":"system","content":system}));
    }
    for (user, assistant) in selected.into_iter().rev() {
        messages.push(json!({"role":"user","content":user}));
        if !assistant.is_empty() {
            messages.push(json!({"role":"assistant","content":assistant}));
        }
    }
    Ok(json!({"messages":messages,"omittedTurns":omitted}))
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn keeps_recent_complete_turns() {
        let v = json!({"system":"habla español","turns":[{"user":"old".repeat(1000),"assistant":"a".repeat(100)},{"user":"nuevo"}],"context":512,"maxTokens":128,"maxTurns":20});
        let result = build(&v).unwrap();
        assert_eq!(result["omittedTurns"], 1);
        assert_eq!(result["messages"][1]["content"], "nuevo");
        assert_eq!(cost("日本語"), 21);
    }
    #[test]
    fn rejects_latest_and_system_overflow() {
        for v in [
            json!({"system":"","turns":[{"user":"文".repeat(1000)}],"context":512,"maxTokens":128,"maxTurns":20}),
            json!({"system":"x".repeat(5000),"turns":[],"context":512,"maxTokens":128,"maxTurns":20}),
        ] {
            assert_eq!(build(&v).unwrap_err(), "context_exceeded");
        }
    }
}
