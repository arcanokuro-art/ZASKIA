//! Tool policy only. Platform adapters retain handlers and approval dialogs.
use serde_json::{json, Value};
pub fn dispatch(v: &Value) -> Result<Value, String> {
    match v["op"].as_str() {
        Some("tools.identifier") => {
            let id = v["id"].as_str().ok_or("tool-id")?;
            let bytes = id.as_bytes();
            if bytes.is_empty()
                || bytes.len() > 80
                || !bytes[0].is_ascii_lowercase()
                || !bytes
                    .iter()
                    .all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b"_.-".contains(b))
            {
                return Err("tool-id".into());
            }
            Ok(json!(true))
        }
        Some("tools.approvalRequired") => {
            let allow = v["allowReads"].as_bool().ok_or("tool-policy")?;
            let risk = v["risk"].as_str().ok_or("tool-policy")?;
            if !["read", "write", "process", "external"].contains(&risk) {
                return Err("tool-policy".into());
            }
            Ok(json!(!(allow && risk == "read")))
        }
        Some("tools.output") => {
            let result = &v["result"];
            if !result.is_object() {
                return Err("tool-output-type".into());
            }
            if serde_json::to_vec(result)
                .map_err(|_| "tool-output-type")?
                .len()
                > 65536
            {
                return Err("tool-output-limit".into());
            }
            Ok(json!(true))
        }
        _ => Err("unknown_operation".into()),
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn automatic_reads_never_authorize_other_risks() {
        for risk in ["read", "write", "process", "external"] {
            for allow in [true, false] {
                assert_eq!(
                    dispatch(
                        &json!({"op":"tools.approvalRequired","risk":risk,"allowReads":allow})
                    )
                    .unwrap(),
                    json!(!(allow && risk == "read"))
                );
            }
        }
        assert!(dispatch(
            &json!({"op":"tools.approvalRequired","risk":"unknown","allowReads":true})
        )
        .is_err());
    }
    #[test]
    fn identifiers_and_utf8_output_limits_fail_closed() {
        for id in ["", "A.run", "files/read", "files.读取"] {
            assert!(dispatch(&json!({"op":"tools.identifier","id":id})).is_err());
        }
        assert!(dispatch(&json!({"op":"tools.identifier","id":"files.read"})).is_ok());
        assert!(
            dispatch(&json!({"op":"tools.output","result":{"text":"界".repeat(23000)}})).is_err()
        );
        assert!(dispatch(&json!({"op":"tools.output","result":{"text":"ok"}})).is_ok());
    }
}
