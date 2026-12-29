use serde_json::{json, Value};
use std::path::Path;
pub fn defaults() -> Value {
    json!({
"onboardingComplete":false,"language":"es","theme":"system","textScale":1.0,"compact":false,"contrast":false,"reduceMotion":false,"modelFolder":"","modelFolders":[],"backupFolder":"",
"threads":4,"context":2048,"maxTokens":512,"temperature":0.7,"historyTurns":20,"requestTimeoutSeconds":180,"showGenerationStats":true,
"comfyAddress":"http://127.0.0.1:8188","voiceAddress":"http://127.0.0.1:8080","speechModel":"","transcriptionModel":"","voiceName":"alloy","idleMinutes":10,"backgroundWork":false,"systemPrompt":"","enterSends":false,"remember":false,"memory":"","startup":"last","lastProject":"","autoLoad":false,"allowNetwork":true,"allowAttachments":true,"largeDownloadMB":1000,"maxDownloads":1,"backupHours":0,"lastBackup":0,"profile":"balanced","customProfiles":[]})
}
fn prefix(s: &str, n: usize) -> String {
    let mut used = 0;
    s.chars()
        .take_while(|c| {
            used += c.len_utf16();
            used <= n
        })
        .collect()
}
pub fn validate(v: &Value) -> Result<Value, String> {
    let input = v.as_object().ok_or("invalid_settings")?;
    let mut out = defaults();
    for (key, default) in defaults().as_object().unwrap() {
        if let Some(value) = input.get(key) {
            let compatible = match default {
                Value::Bool(_) => value.is_boolean(),
                Value::String(_) => value.is_string(),
                Value::Number(_) => value.is_number(),
                Value::Array(_) => value.is_array(),
                _ => false,
            };
            if compatible {
                out[key] = value.clone();
            }
        }
    }
    for (key, min, max, float) in [
        ("threads", 1., 64., false),
        ("context", 512., 32768., false),
        ("maxTokens", 32., 8192., false),
        ("temperature", 0., 2., true),
        ("textScale", 0.8, 1.8, true),
        ("idleMinutes", 0., 120., false),
        ("backupHours", 0., 168., false),
        ("historyTurns", 1., 100., false),
        ("requestTimeoutSeconds", 30., 1800., false),
        ("maxDownloads", 1., 3., false),
        ("largeDownloadMB", 100., 20000., false),
        ("lastBackup", 0., 9000000000000000., false),
    ] {
        let number = out[key]
            .as_f64()
            .ok_or("invalid_setting_number")?
            .clamp(min, max);
        out[key] = if float {
            json!(number)
        } else {
            json!(number as i64)
        };
    }
    for (key, choices, fallback) in [
        ("language", vec!["es", "en", "zh", "ko", "ja", "fr"], "es"),
        ("theme", vec!["system", "light", "dark"], "system"),
        ("startup", vec!["last", "new"], "last"),
    ] {
        if !choices.contains(&out[key].as_str().unwrap()) {
            out[key] = json!(fallback);
        }
    }
    let mut folders = Vec::new();
    for p in out["modelFolders"].as_array().unwrap() {
        if let Some(s) = p.as_str() {
            if !s.is_empty() && !folders.contains(&json!(s)) {
                folders.push(json!(s));
            }
        }
    }
    out["modelFolders"] = json!(folders);
    let mut profiles = Vec::new();
    for p in out["customProfiles"].as_array().unwrap().iter().take(50) {
        if let (Some(name), Some(values)) = (p["name"].as_str(), p["values"].as_object()) {
            let mut kept = serde_json::Map::new();
            for k in [
                "threads",
                "context",
                "maxTokens",
                "temperature",
                "systemPrompt",
                "idleMinutes",
            ] {
                if let Some(v) = values.get(k) {
                    kept.insert(k.into(), v.clone());
                }
            }
            profiles.push(json!({"name":prefix(name,60),"values":kept}));
        }
    }
    out["customProfiles"] = json!(profiles);
    for key in ["memory", "systemPrompt"] {
        out[key] = json!(prefix(out[key].as_str().unwrap(), 8000));
    }
    Ok(out)
}
pub fn profile(id: &str) -> Value {
    match id {
        "economy" => {
            json!({"profile":id,"threads":2,"context":1024,"maxTokens":256,"idleMinutes":3})
        }
        "creative" => {
            json!({"profile":id,"temperature":1.0,"systemPrompt":"Help with creative writing.","maxTokens":1024})
        }
        "code" => {
            json!({"profile":id,"temperature":0.2,"systemPrompt":"Help with programming. Explain and verify your assumptions.","maxTokens":1024})
        }
        _ => {
            json!({"profile":"balanced","threads":4,"context":2048,"maxTokens":512,"temperature":0.7,"systemPrompt":"","idleMinutes":10})
        }
    }
}
pub fn read(path: &Path) -> Result<Value, String> {
    let data = crate::persistence::read(path)?;
    Ok(json!({"exists":data.is_some(),"settings":validate(data.as_ref().unwrap_or(&defaults()))?}))
}
pub fn save(path: &Path, data: &Value) -> Result<Value, String> {
    crate::persistence::write(path, &validate(data)?)
}
