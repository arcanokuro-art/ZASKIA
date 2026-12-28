//! Starter model metadata only. Fetching a catalog never downloads model weights.
use serde_json::{json, Value};
pub fn models() -> Value {
    json!([
{"name":"Qwen2.5 0.5B Instruct · Q4_K_M","repo":"Qwen/Qwen2.5-0.5B-Instruct-GGUF","filename":"qwen2.5-0.5b-instruct-q4_k_m.gguf","approximateBytes":429000000},
{"name":"Qwen2.5 1.5B Instruct · Q4_K_M","repo":"Qwen/Qwen2.5-1.5B-Instruct-GGUF","filename":"qwen2.5-1.5b-instruct-q4_k_m.gguf","approximateBytes":1120000000},
{"name":"Qwen2.5 3B Instruct · Q4_K_M","repo":"Qwen/Qwen2.5-3B-Instruct-GGUF","filename":"qwen2.5-3b-instruct-q4_k_m.gguf","approximateBytes":2100000000}])
}
pub fn dispatch(v: &Value) -> Result<Value, String> {
    match v["op"].as_str() {
        Some("starter.models") => Ok(models()),
        Some("starter.suggest") => {
            let advice = crate::hardware::dispatch(
                &json!({"op":"hardware.advice","hardware":v["hardware"]}),
            )?;
            let models = models();
            let models = models.as_array().ok_or("starter_catalog")?;
            let budget = advice["weightBudgetBytes"].as_u64().unwrap_or(429000000);
            Ok(models
                .iter()
                .rev()
                .find(|m| m["approximateBytes"].as_u64().is_some_and(|n| n <= budget))
                .unwrap_or(&models[0])
                .clone())
        }
        Some("starter.resolve") => {
            if v["allowNetwork"] != true {
                return Err("network_disabled".into());
            }
            let repo = v["repo"].as_str().ok_or("download_repo")?;
            let filename = v["filename"].as_str().ok_or("download_filename")?;
            crate::private_storage::download(
                &json!({"repo":repo,"revision":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","metadata":{"rfilename":filename}}),
            )?;
            let mut url = reqwest::Url::parse("https://huggingface.co/api/models/")
                .map_err(|_| "starter_url")?;
            url.path_segments_mut()
                .map_err(|_| "starter_url")?
                .pop_if_empty()
                .extend(repo.split('/'));
            url.query_pairs_mut().append_pair("blobs", "true");
            let client = reqwest::Client::builder()
                .no_proxy()
                .redirect(reqwest::redirect::Policy::none())
                .connect_timeout(std::time::Duration::from_secs(15))
                .timeout(std::time::Duration::from_secs(30))
                .build()
                .map_err(|_| "starter_network")?;
            let detail = crate::download_transport::runtime()?.block_on(async {
                let mut response = client
                    .get(url)
                    .send()
                    .await
                    .map_err(|_| "starter_network")?;
                if response.status() != reqwest::StatusCode::OK {
                    return Err("starter_http");
                }
                let mut bytes = Vec::new();
                while let Some(chunk) = response.chunk().await.map_err(|_| "starter_network")? {
                    if bytes.len() + chunk.len() > 4 * 1024 * 1024 {
                        return Err("starter_limit");
                    }
                    bytes.extend_from_slice(&chunk);
                }
                serde_json::from_slice::<Value>(&bytes).map_err(|_| "starter_response")
            })?;
            let revision = detail["sha"]
                .as_str()
                .filter(|s| {
                    s.len() == 40
                        && s.bytes()
                            .all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b))
                })
                .ok_or("download_revision")?;
            let metadata = detail["siblings"]
                .as_array()
                .and_then(|files| files.iter().find(|f| f["rfilename"] == filename))
                .ok_or("starter_missing")?;
            crate::private_storage::download(
                &json!({"repo":repo,"revision":revision,"metadata":metadata}),
            )?;
            let license = match &detail["cardData"]["license"] {
                Value::Null => "Consultar ficha del modelo".to_string(),
                Value::String(s) => s.clone(),
                value => value.to_string(),
            };
            Ok(json!({"revision":revision,"metadata":metadata,"license":license}))
        }
        _ => Err("unknown_operation".into()),
    }
}
