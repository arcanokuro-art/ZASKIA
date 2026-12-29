//! Download policy and dispatch to the owned native streaming transport.
use serde_json::{json, Value};

// Dart's native int and file offsets are signed 64-bit, including over the ABI.
fn size(value: &Value) -> Result<u64, String> {
    value
        .as_u64()
        .filter(|n| *n <= i64::MAX as u64)
        .ok_or("transfer_invalid_size".into())
}

fn optional_size(value: &Value) -> Result<Option<u64>, String> {
    if value.is_null() {
        Ok(None)
    } else {
        size(value).map(Some)
    }
}

fn decimal(text: &str) -> Result<u64, String> {
    if text.is_empty() || !text.bytes().all(|c| c.is_ascii_digit()) {
        return Err("transfer_invalid_range".into());
    }
    text.parse::<u64>()
        .ok()
        .filter(|n| *n <= i64::MAX as u64)
        .ok_or("transfer_invalid_range".into())
}

pub fn dispatch(request: &Value) -> Result<Value, String> {
    match request["op"].as_str() {
        Some("transfer.validate") => {
            optional_size(&request["expectedSize"])?;
            let sha = if request["sha"].is_null() {
                None
            } else {
                let text = request["sha"].as_str().ok_or("transfer_invalid_sha")?;
                if text.len() != 64 || !text.bytes().all(|c| c.is_ascii_hexdigit()) {
                    return Err("transfer_invalid_sha".into());
                }
                Some(text.to_ascii_lowercase())
            };
            Ok(json!({"sha":sha}))
        }
        Some("transfer.plan") => plan(request),
        Some(
            "transfer.start" | "transfer.poll" | "transfer.cancel" | "transfer.release"
            | "transfer.freeSpace",
        ) => crate::download_transport::dispatch(request),
        _ => Err("unknown_operation".into()),
    }
}

fn plan(request: &Value) -> Result<Value, String> {
    let offset = size(&request["offset"])?;
    let expected = optional_size(&request["expectedSize"])?;
    let length = optional_size(&request["contentLength"])?;
    if !request["encoding"].is_null() {
        let encoding = request["encoding"].as_str().ok_or("transfer_encoding")?;
        if !encoding.eq_ignore_ascii_case("identity") {
            return Err("transfer_encoding".into());
        }
    }
    match request["status"].as_u64() {
        Some(206) => {
            let range = request["range"]
                .as_str()
                .filter(|s| s.len() <= 96)
                .and_then(|s| s.strip_prefix("bytes "))
                .ok_or("transfer_invalid_range")?;
            let (interval, total) = range.split_once('/').ok_or("transfer_invalid_range")?;
            let (start, end) = interval.split_once('-').ok_or("transfer_invalid_range")?;
            let (start, end, total) = (decimal(start)?, decimal(end)?, decimal(total)?);
            // This adapter requests the entire remainder, not multipart ranges.
            if start != offset
                || start > end
                || end >= total
                || end != total - 1
                || expected.is_some_and(|n| n != total)
                || length.is_some_and(|n| n != end - start + 1)
            {
                return Err("transfer_invalid_range".into());
            }
            Ok(json!({"offset":offset,"total":total}))
        }
        Some(200) => {
            if !request["range"].is_null() || expected.zip(length).is_some_and(|(a, b)| a != b) {
                return Err("transfer_size_mismatch".into());
            }
            Ok(json!({"offset":0,"total":expected.or(length)}))
        }
        _ => Err("transfer_http_status".into()),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    fn response() -> Value {
        json!({"op":"transfer.plan","status":206,"offset":4,"expectedSize":8,
            "contentLength":4,"range":"bytes 4-7/8"})
    }
    #[test]
    fn resume_and_restart_have_exact_offsets() {
        assert_eq!(
            dispatch(&response()).unwrap(),
            json!({"offset":4,"total":8})
        );
        let mut r = response();
        r["status"] = json!(200);
        r["range"] = Value::Null;
        r["contentLength"] = json!(8);
        assert_eq!(dispatch(&r).unwrap(), json!({"offset":0,"total":8}));
    }
    #[test]
    fn rejects_invalid_or_incomplete_ranges_before_writes() {
        for range in [
            "bytes 4-3/8",
            "bytes 4-8/8",
            "bytes 4-6/8",
            "bytes 0-7/8",
            "bytes 4-7/9",
            "bytes 4-7/*",
            "bytes +4-7/8",
            "bytes 4-7/0",
            "bytes 4-7/9223372036854775808",
            "bytes 4-7/8\n",
        ] {
            let mut r = response();
            r["range"] = json!(range);
            assert!(dispatch(&r).is_err(), "accepted {range}");
        }
        let mut r = response();
        r["contentLength"] = json!(3);
        assert!(dispatch(&r).is_err());
        r = response();
        r["encoding"] = json!("gzip");
        assert!(dispatch(&r).is_err());
    }
    #[test]
    fn hash_and_sizes_are_never_silently_ignored() {
        let mut r = json!({"op":"transfer.validate","sha":"AB".repeat(32)});
        assert_eq!(dispatch(&r).unwrap()["sha"], "ab".repeat(32));
        for sha in [json!(""), json!("z".repeat(64)), json!(12)] {
            r["sha"] = sha;
            assert!(dispatch(&r).is_err());
        }
        r["sha"] = Value::Null;
        r["expectedSize"] = json!(-1);
        assert!(dispatch(&r).is_err());
    }
}
