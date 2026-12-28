//! Trusted-origin release metadata validation. No installation or network IO.
use serde_json::{json, Value};
fn tag(text: &str) -> bool {
    let text = text.strip_prefix('v').unwrap_or(text);
    let bytes = text.as_bytes();
    let mut index = 0;
    for component in 0..3 {
        let start = index;
        while index < bytes.len() && bytes[index].is_ascii_digit() {
            index += 1;
        }
        if index == start {
            return false;
        }
        if component < 2 {
            if bytes.get(index) != Some(&b'.') {
                return false;
            }
            index += 1;
        }
    }
    if index == bytes.len() {
        return true;
    }
    matches!(bytes[index], b'.' | b'-')
        && index + 1 < bytes.len()
        && bytes[index + 1..]
            .iter()
            .all(|c| c.is_ascii_alphanumeric() || b".-".contains(c))
}
pub fn dispatch(v: &Value) -> Result<Value, String> {
    let kind = v["kind"]
        .as_str()
        .filter(|s| matches!(*s, "ollama" | "comfy"))
        .ok_or("engine_kind")?;
    let release = &v["release"];
    let version = release["tag_name"]
        .as_str()
        .filter(|s| s.len() <= 160 && tag(s))
        .ok_or("engine_version")?;
    if kind == "comfy" {
        if v["commit"].is_null() {
            return Ok(
                json!({"version":version,"commitPath":format!("/repos/Comfy-Org/ComfyUI/commits/{version}")}),
            );
        }
        let revision = v["commit"]["sha"]
            .as_str()
            .filter(|s| {
                s.len() == 40
                    && s.bytes()
                        .all(|c| c.is_ascii_digit() || (b'a'..=b'f').contains(&c))
            })
            .ok_or("engine_revision")?;
        return Ok(json!({"version":version,"revision":revision}));
    }
    let asset = release["assets"]
        .as_array()
        .and_then(|a| a.iter().find(|a| a["name"] == "ollama-linux-amd64.tar.zst"))
        .ok_or("engine_release_asset")?;
    let hash = asset["digest"]
        .as_str()
        .and_then(|s| s.strip_prefix("sha256:"))
        .filter(|s| {
            s.len() == 64
                && s.bytes()
                    .all(|c| c.is_ascii_digit() || (b'a'..=b'f').contains(&c))
        })
        .ok_or("engine_release_hash")?;
    let url=asset["browser_download_url"].as_str().filter(|s|*s==format!("https://github.com/ollama/ollama/releases/download/{version}/ollama-linux-amd64.tar.zst")).ok_or("engine_release_origin")?;
    let bytes = asset["size"]
        .as_u64()
        .filter(|n| *n <= i64::MAX as u64)
        .ok_or("engine_release_size")?;
    Ok(json!({"version":version,"revision":version,"url":url,"sha256":hash,"bytes":bytes}))
}
