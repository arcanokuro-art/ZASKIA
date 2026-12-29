//! Engine protocol data only. Transport and UI remain separate; no generation here.
use serde_json::{json, Value};
fn text<'a>(v: &'a Value, key: &str) -> Result<&'a str, String> {
    v[key]
        .as_str()
        .ok_or_else(|| format!("media_protocol_{key}"))
}
fn strings(v: &Value) -> Result<Value, String> {
    if !v.is_array() || !v.as_array().unwrap().iter().all(Value::is_string) {
        return Err("media_protocol_list".into());
    }
    Ok(v.clone())
}
pub fn dispatch(v: &Value) -> Result<Value, String> {
    match text(v, "op")? {
        "mediaProtocol.checkpoints" => strings(&v["response"]),
        "mediaProtocol.voiceModels" => {
            let empty = vec![];
            let data = if v["response"]["data"].is_null() {
                &empty
            } else {
                v["response"]["data"].as_array().ok_or("voice_response")?
            };
            Ok(Value::Array(
                data.iter()
                    .map(|m| {
                        m["id"]
                            .as_str()
                            .map(|s| json!(s))
                            .ok_or("voice_response".to_string())
                    })
                    .collect::<Result<_, _>>()?,
            ))
        }
        "mediaProtocol.speech" => {
            let input = text(v, "text")?;
            let model = text(v, "model")?;
            if input.trim().is_empty() || model.trim().is_empty() {
                return Err("voice_input".into());
            }
            Ok(
                json!({"input":input,"model":model,"voice":text(v,"voice")?,"response_format":"wav"}),
            )
        }
        "mediaProtocol.transcriptionFields" => {
            let model = text(v, "model")?;
            if model.trim().is_empty() {
                return Err("voice_model".into());
            }
            Ok(json!({"model":model,"response_format":"json"}))
        }
        "mediaProtocol.transcription" => Ok(json!(v["response"]["text"]
            .as_str()
            .ok_or("voice_transcription")?)),
        "mediaProtocol.upload" => {
            let r = &v["response"];
            let name = r["name"]
                .as_str()
                .filter(|s| !s.is_empty())
                .ok_or("comfy_upload")?;
            let folder = r["subfolder"].as_str().unwrap_or("");
            Ok(json!(if folder.is_empty() {
                name.to_owned()
            } else {
                format!("{folder}/{name}")
            }))
        }
        "mediaProtocol.validateNodes" => {
            let workflow = v["workflow"]
                .as_object()
                .filter(|m| !m.is_empty())
                .ok_or("comfy_workflow")?;
            let nodes = v["nodes"].as_object().ok_or("comfy_nodes")?;
            let mut missing = Vec::new();
            for node in workflow.values() {
                let name = node["class_type"].as_str().ok_or("comfy_workflow")?;
                if !nodes.contains_key(name) && !missing.contains(&name) {
                    missing.push(name);
                }
            }
            Ok(json!(missing))
        }
        "mediaProtocol.submission" => {
            if !v["workflow"].is_object() {
                return Err("comfy_workflow".into());
            }
            let mut random = [0u8; 16];
            getrandom::getrandom(&mut random).map_err(|_| "workflow_random")?;
            Ok(
                json!({"prompt":v["workflow"],"client_id":format!("zaskia-{:032x}",u128::from_be_bytes(random))}),
            )
        }
        "mediaProtocol.submitted" => {
            let r = &v["response"];
            if !r["error"].is_null() {
                return Err("comfy_rejected".into());
            }
            Ok(json!(r["prompt_id"]
                .as_str()
                .filter(|s| !s.is_empty() && s.len() <= 1024)
                .ok_or("comfy_rejected")?))
        }
        // ComfyUI's global interrupt cannot atomically target a prompt. Deleting
        // only our queue entry avoids racing with a different client's job.
        "mediaProtocol.cancelPlan" => {
            let id = text(v, "id")?.to_owned();
            if id.is_empty() || id.len() > 1024 {
                return Err("comfy_rejected".into());
            }
            Ok(json!({"path":"/queue","body":{"delete":[id]}}))
        }
        "mediaProtocol.history" => {
            let id = text(v, "id")?;
            let job = &v["response"][id];
            let status = &job["status"];
            if status["status_str"] == "error" {
                return Err("comfy_failed".into());
            }
            if status["completed"] != true && status["status_str"] != "success" {
                return Ok(json!({"done":false}));
            }
            let mut files = Vec::new();
            if let Some(outputs) = job["outputs"].as_object() {
                for raw in outputs.values() {
                    for kind in ["images", "audio", "gifs", "videos"] {
                        if let Some(items) = raw[kind].as_array() {
                            for item in items {
                                let Some(name) = item["filename"].as_str() else {
                                    continue;
                                };
                                let ext =
                                    name.rsplit('.').next().unwrap_or("").to_ascii_lowercase();
                                if ![
                                    "png", "jpg", "jpeg", "webp", "gif", "wav", "mp3", "flac",
                                    "ogg", "mp4", "webm", "mov",
                                ]
                                .contains(&ext.as_str())
                                {
                                    continue;
                                }
                                files.push(json!({"extension":ext,"query":{"filename":name,"subfolder":item["subfolder"].as_str().unwrap_or(""),"type":item["type"].as_str().unwrap_or("output")}}));
                            }
                        }
                    }
                }
            }
            if files.is_empty() {
                return Err("comfy_no_files".into());
            }
            Ok(json!({"done":true,"files":files}))
        }
        "mediaProtocol.imageWorkflow" => {
            let image = v["image"].as_str();
            let mut flow = json!({
                "1":{"class_type":"CheckpointLoaderSimple","inputs":{"ckpt_name":text(v,"checkpoint")?}},
                "2":{"class_type":"CLIPTextEncode","inputs":{"text":text(v,"prompt")?,"clip":["1",1]}},
                "3":{"class_type":"CLIPTextEncode","inputs":{"text":text(v,"negative")?,"clip":["1",1]}},
                "5":{"class_type":"KSampler","inputs":{"model":["1",0],"positive":["2",0],"negative":["3",0],"latent_image":["4",0],"seed":v["seed"],"steps":v["steps"],"cfg":v["cfg"],"sampler_name":"euler","scheduler":"normal","denoise":if image.is_some(){v["denoise"].clone()}else{json!(1.0)}}},
                "6":{"class_type":"VAEDecode","inputs":{"samples":["5",0],"vae":["1",2]}},
                "7":{"class_type":"SaveImage","inputs":{"images":["6",0],"filename_prefix":"ZASKIA"}}
            });
            if let Some(image) = image {
                flow["8"] = json!({"class_type":"LoadImage","inputs":{"image":image}});
                flow["4"] =
                    json!({"class_type":"VAEEncode","inputs":{"pixels":["8",0],"vae":["1",2]}});
            } else {
                flow["4"] = json!({"class_type":"EmptyLatentImage","inputs":{"width":v["width"],"height":v["height"],"batch_size":1}});
            }
            Ok(flow)
        }
        _ => Err("unknown_operation".into()),
    }
}
