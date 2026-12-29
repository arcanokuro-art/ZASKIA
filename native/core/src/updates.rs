//! Release discovery and comparison; this service never installs an update.
use serde_json::{json, Value};
fn version(text: &str) -> Option<[u64; 3]> {
    let mut parts = text.split('.');
    let mut result = [0; 3];
    for part in &mut result {
        let s = parts.next()?;
        if s.is_empty() || !s.bytes().all(|b| b.is_ascii_digit()) {
            return None;
        }
        *part = s.parse().ok()?;
    }
    if parts.next().is_some() {
        None
    } else {
        Some(result)
    }
}
fn newer(a: &str, b: &str) -> bool {
    version(a).zip(version(b)).is_some_and(|(a, b)| a > b)
}
fn select(v: &Value) -> Result<Value, String> {
    let current = v["version"]
        .as_str()
        .filter(|s| version(s).is_some())
        .ok_or("update_version")?;
    let system = v["system"].as_str().ok_or("update_system")?;
    let suffix = match system {
        "linux" => "-linux-amd64.deb",
        "android" => ".apk",
        "windows" => "-windows-x64.zip",
        "macos" => {
            if v["architecture"] == "ARM64" {
                "-macos-arm64.zip"
            } else {
                "-macos-x86_64.zip"
            }
        }
        _ => return Ok(Value::Null),
    };
    for release in v["entries"]
        .as_array()
        .ok_or("update_response")?
        .iter()
        .take(100)
    {
        if release["draft"] == true {
            continue;
        }
        let Some(tag) = release["tag_name"].as_str() else {
            continue;
        };
        let tag = tag.strip_prefix('v').unwrap_or(tag);
        if !newer(tag, current) {
            continue;
        }
        for asset in release["assets"].as_array().into_iter().flatten() {
            if !asset["name"]
                .as_str()
                .is_some_and(|n| n.to_ascii_lowercase().ends_with(suffix))
            {
                continue;
            }
            let Some(url) = asset["browser_download_url"].as_str() else {
                continue;
            };
            let Ok(parsed) = reqwest::Url::parse(url) else {
                continue;
            };
            if parsed.scheme() != "https"
                || parsed.host_str() != Some("github.com")
                || !parsed.username().is_empty()
                || parsed.password().is_some()
                || !parsed
                    .path()
                    .starts_with("/arcanokuro-art/ZASKIA/releases/download/")
            {
                continue;
            }
            return Ok(json!({"version":tag,"url":url}));
        }
    }
    Ok(Value::Null)
}
pub fn dispatch(v: &Value) -> Result<Value, String> {
    match v["op"].as_str() {
        Some("updates.newer") => Ok(json!(newer(
            v["a"].as_str().ok_or("update_version")?,
            v["b"].as_str().ok_or("update_version")?
        ))),
        Some("updates.select") => select(v),
        Some("updates.check") => {
            if v["allowNetwork"] != true {
                return Err("network_disabled".into());
            }
            let current = v["version"]
                .as_str()
                .filter(|s| version(s).is_some())
                .ok_or("update_version")?;
            let client = reqwest::Client::builder()
                .no_proxy()
                .redirect(reqwest::redirect::Policy::none())
                .connect_timeout(std::time::Duration::from_secs(10))
                .timeout(std::time::Duration::from_secs(30))
                .user_agent(format!("ZASKIA/{current}"))
                .build()
                .map_err(|_| "update_network")?;
            let entries = crate::download_transport::runtime()?.block_on(async {
                let mut response = client
                    .get("https://api.github.com/repos/arcanokuro-art/ZASKIA/releases?per_page=20")
                    .send()
                    .await
                    .map_err(|_| "update_network")?;
                if response.status() != reqwest::StatusCode::OK {
                    return Err("update_http");
                }
                let mut bytes = Vec::new();
                while let Some(chunk) = response.chunk().await.map_err(|_| "update_network")? {
                    if bytes.len() + chunk.len() > 4_000_000 {
                        return Err("update_response_limit");
                    }
                    bytes.extend_from_slice(&chunk);
                }
                serde_json::from_slice::<Value>(&bytes).map_err(|_| "update_response")
            })?;
            let mut request = v.clone();
            request["entries"] = entries;
            select(&request)
        }
        _ => Err("unknown_operation".into()),
    }
}
