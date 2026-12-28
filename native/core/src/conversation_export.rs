//! Portable conversation interchange. Imported attachment paths are never used.
use serde_json::{json, Value};
fn parse(text: &str) -> Result<Value, String> {
    if text.len() > 16 * 1024 * 1024 {
        return Err("conversation_size".into());
    }
    let data: Value = serde_json::from_str(text).map_err(|_| "conversation_json")?;
    let messages = data["messages"]
        .as_array()
        .filter(|a| a.len() <= 10000)
        .ok_or("conversation_messages")?;
    Ok(Value::Array(messages.iter().map(|m|{
        let text=m["text"].as_str().ok_or("conversation_message")?;let answer=m["answer"].as_str().ok_or("conversation_message")?;
        Ok(json!({"text":text,"answer":answer,"attachments":[],"mode":"chat","note":"","status":m["status"].as_str().unwrap_or("imported")}))
    }).collect::<Result<_,String>>()?))
}
fn markdown(v: &Value) -> Result<String, String> {
    let name = v["name"].as_str().ok_or("conversation_name")?;
    let messages = v["messages"]
        .as_array()
        .filter(|a| a.len() <= 10000)
        .ok_or("conversation_messages")?;
    let mut out = format!("# {name}\n\n");
    for (index, m) in messages.iter().enumerate() {
        if index > 0 {
            out.push('\n');
        }
        out.push_str(&format!(
            "## Usuario\n\n{}\n\n## ZASKIA\n\n{}\n",
            m["text"].as_str().ok_or("conversation_message")?,
            m["answer"].as_str().unwrap_or("")
        ));
        if out.len() > 16 * 1024 * 1024 {
            return Err("conversation_size".into());
        }
    }
    Ok(out)
}
pub fn dispatch(v: &Value) -> Result<Value, String> {
    match v["op"].as_str() {
        Some("conversation.parse") => parse(v["text"].as_str().ok_or("conversation_json")?),
        Some("conversation.import") => parse(&crate::app_files::text(
            std::path::Path::new(v["path"].as_str().ok_or("app_file_path")?),
            16 * 1024 * 1024,
        )?),
        Some("conversation.markdown") => Ok(json!(markdown(v)?)),
        _ => Err("unknown_operation".into()),
    }
}
