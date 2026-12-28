//! Backend metrics and benchmark counters. Text fragments are never token counts.
use serde_json::{json, Value};
fn integer(v: &Value) -> Option<i64> {
    v.as_i64().or_else(|| v.as_f64().map(|n| n as i64))
}
fn metrics(v: &Value) -> Value {
    json!({"loadMs":integer(&v["loadMs"]),"firstTokenMs":integer(&v["firstTokenMs"]),"tokens":integer(&v["tokens"]),"evaluationNs":v["evaluationNs"].as_f64()})
}
pub fn validate(v: &Value) -> Result<Value, String> {
    if v["schema"] != 1
        || !v["id"].is_string()
        || v["generatedCharacters"].as_i64().is_none()
        || v["totalSeconds"].as_f64().is_none_or(|n| n <= 0.)
    {
        return Err("benchmark_invalid".into());
    }
    Ok(v.clone())
}
pub fn dispatch(v: &Value) -> Result<Value, String> {
    match v["op"].as_str() {
        Some("metrics.normalize") => Ok(metrics(&v["metrics"])),
        Some("metrics.observe") => {
            let mut state = metrics(&v["metrics"]);
            let event = &v["event"];
            if let Some(ms) = event["zaskia_load_ms"].as_i64() {
                state["loadMs"] = json!(ms);
            }
            if state["firstTokenMs"].is_null()
                && event["message"]["content"]
                    .as_str()
                    .is_some_and(|s| !s.is_empty())
            {
                state["firstTokenMs"] = json!(v["elapsedMs"].as_i64().ok_or("metrics_elapsed")?);
            }
            if let Some(n) = integer(&event["eval_count"]) {
                state["tokens"] = json!(n);
            }
            if let Some(n) = event["eval_duration"].as_f64() {
                state["evaluationNs"] = json!(n);
            }
            Ok(state)
        }
        Some("metrics.rate") => {
            let state = metrics(&v["metrics"]);
            Ok(json!(state["tokens"]
                .as_i64()
                .zip(state["evaluationNs"].as_f64().filter(|n| *n > 0.))
                .map(|(tokens, ns)| tokens as f64 * 1e9 / ns)))
        }
        Some("benchmark.validate") => validate(&v["result"]),
        Some("benchmark.initial") => Ok(
            json!({"first":Value::Null,"tokens":Value::Null,"reportedRate":Value::Null,"finished":false,"units":0,"characters":0}),
        ),
        Some("benchmark.observe") => {
            let mut state = v["state"].clone();
            let event = &v["event"];
            if let Some(content) = event["message"]["content"]
                .as_str()
                .filter(|s| !s.is_empty())
            {
                let units = state["units"]
                    .as_u64()
                    .ok_or("benchmark_state")?
                    .checked_add(content.encode_utf16().count() as u64)
                    .filter(|n| *n <= 262144)
                    .ok_or("benchmark_output_limit")?;
                state["units"] = json!(units);
                state["characters"] = json!(
                    state["characters"].as_u64().ok_or("benchmark_state")?
                        + content.chars().count() as u64
                );
                if state["first"].is_null() {
                    state["first"] =
                        json!(v["elapsedMicros"].as_u64().ok_or("benchmark_time")? as f64 / 1e6);
                }
            }
            if let Some(tokens) = event["eval_count"]
                .as_u64()
                .filter(|n| *n > 0 && *n <= i64::MAX as u64)
            {
                state["tokens"] = json!(tokens);
            }
            if let Some((tokens, ns)) = state["tokens"]
                .as_u64()
                .zip(event["eval_duration"].as_f64().filter(|n| *n > 0.))
            {
                state["reportedRate"] = json!(tokens as f64 * 1e9 / ns);
            }
            if event["done"] == true {
                state["finished"] = json!(true);
            }
            Ok(state)
        }
        Some("benchmark.finish") => {
            let state = &v["state"];
            if state["finished"] != true || (state["characters"] == 0 && state["tokens"].is_null())
            {
                return Err("benchmark_incomplete".into());
            }
            let total = v["elapsedMicros"].as_u64().ok_or("benchmark_time")?.max(1) as f64 / 1e6;
            let count = state["characters"].as_u64().ok_or("benchmark_state")?;
            let tokens = state["tokens"].as_u64();
            let mut result = v["metadata"]
                .as_object()
                .ok_or("benchmark_metadata")?
                .clone();
            let fields = json!({"schema":1,"id":v["id"],"createdAt":v["createdAt"],"protocol":"zaskia-text-128-v1","requestedMaxTokens":128,"temperature":0.,"generatedCharacters":count,"totalSeconds":total,"firstTextSeconds":state["first"],"charactersPerSecond":count as f64/total,"completionTokens":tokens,"endToEndTokensPerSecond":tokens.map(|n|n as f64/total),"backendTokensPerSecond":state["reportedRate"]});
            result.extend(fields.as_object().ok_or("benchmark_state")?.clone());
            validate(&json!(result))
        }
        _ => Err("unknown_operation".into()),
    }
}
