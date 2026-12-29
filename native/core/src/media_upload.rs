//! Streaming multipart from a user-selected regular file, with bounded buffers.
use futures_core::Stream;
use serde_json::Value;
use std::{
    fs::File,
    future::Future,
    io::{self, Read},
    path::Path,
    pin::Pin,
    task::{Context, Poll},
};
type Reading = tokio::task::JoinHandle<(File, io::Result<Vec<u8>>)>;
struct Upload {
    prefix: Option<Vec<u8>>,
    file: Option<File>,
    reading: Option<Reading>,
    remaining: u64,
    suffix: Option<Vec<u8>>,
}
impl Drop for Upload {
    fn drop(&mut self) {
        if let Some(reading) = self.reading.take() {
            reading.abort();
        }
    }
}
impl Stream for Upload {
    type Item = Result<Vec<u8>, io::Error>;
    fn poll_next(self: Pin<&mut Self>, cx: &mut Context<'_>) -> Poll<Option<Self::Item>> {
        let this = self.get_mut();
        if let Some(prefix) = this.prefix.take() {
            return Poll::Ready(Some(Ok(prefix)));
        }
        if this.remaining == 0 {
            return Poll::Ready(this.suffix.take().map(Ok));
        }
        if this.reading.is_none() {
            let Some(mut file) = this.file.take() else {
                return Poll::Ready(Some(Err(io::Error::other("upload state"))));
            };
            let size = this.remaining.min(65536) as usize;
            this.reading = Some(tokio::task::spawn_blocking(move || {
                let mut bytes = vec![0; size];
                let result = file.read_exact(&mut bytes).map(|_| bytes);
                (file, result)
            }));
        }
        let Some(reading) = this.reading.as_mut() else {
            return Poll::Ready(None);
        };
        match Pin::new(reading).poll(cx) {
            Poll::Pending => Poll::Pending,
            Poll::Ready(result) => {
                this.reading = None;
                match result {
                    Ok((file, Ok(bytes))) => {
                        this.file = Some(file);
                        this.remaining -= bytes.len() as u64;
                        Poll::Ready(Some(Ok(bytes)))
                    }
                    Ok((_, Err(error))) => {
                        this.remaining = 0;
                        this.suffix = None;
                        Poll::Ready(Some(Err(error)))
                    }
                    Err(_) => {
                        this.remaining = 0;
                        this.suffix = None;
                        Poll::Ready(Some(Err(io::Error::other("upload reader"))))
                    }
                }
            }
        }
    }
}
fn key(text: &str) -> bool {
    !text.is_empty()
        && text.len() <= 64
        && text.bytes().all(|c| c.is_ascii_alphanumeric() || c == b'_')
}
pub fn body(v: &Value) -> Result<(reqwest::Body, String, u64), String> {
    let source = Path::new(v["path"].as_str().ok_or("media_upload_path")?);
    let path = source.canonicalize().map_err(|_| "media_upload_file")?;
    let file = crate::download_transport::open_file(&path, false, false)?;
    let size = file.metadata().map_err(|_| "media_upload_file")?.len();
    if size > i64::MAX as u64 {
        return Err("media_upload_limit".into());
    }
    let field = v["key"]
        .as_str()
        .filter(|s| key(s))
        .ok_or("media_upload_field")?;
    let fields = v["fields"]
        .as_object()
        .filter(|m| m.len() <= 32)
        .ok_or("media_upload_field")?;
    let mut random = [0u8; 16];
    getrandom::getrandom(&mut random).map_err(|_| "media_random")?;
    let boundary = format!("Zaskia{:032x}", u128::from_be_bytes(random));
    let mut prefix = String::new();
    for (name, value) in fields {
        if !key(name) {
            return Err("media_upload_field".into());
        }
        let value = value
            .as_str()
            .filter(|s| s.len() <= 16384)
            .ok_or("media_upload_field")?;
        prefix.push_str(&format!(
            "--{boundary}\r\nContent-Disposition: form-data; name=\"{name}\"\r\n\r\n{value}\r\n"
        ));
        if prefix.len() > 65536 {
            return Err("media_upload_limit".into());
        }
    }
    let extension = source
        .extension()
        .and_then(|s| s.to_str())
        .unwrap_or("")
        .to_ascii_lowercase();
    let extension = if !extension.is_empty()
        && extension.len() <= 8
        && extension.bytes().all(|c| c.is_ascii_alphanumeric())
    {
        extension.as_str()
    } else {
        "bin"
    };
    prefix.push_str(&format!("--{boundary}\r\nContent-Disposition: form-data; name=\"{field}\"; filename=\"input.{extension}\"\r\nContent-Type: application/octet-stream\r\n\r\n"));
    let suffix = format!("\r\n--{boundary}--\r\n").into_bytes();
    let length = size
        .checked_add(prefix.len() as u64)
        .and_then(|n| n.checked_add(suffix.len() as u64))
        .ok_or("media_upload_limit")?;
    let upload = Upload {
        prefix: Some(prefix.into_bytes()),
        file: Some(file),
        reading: None,
        remaining: size,
        suffix: Some(suffix),
    };
    Ok((
        reqwest::Body::wrap_stream(upload),
        format!("multipart/form-data; boundary={boundary}"),
        length,
    ))
}
