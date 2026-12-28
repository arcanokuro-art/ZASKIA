//! Managed engine publication/rollback and pinned build plans. No commands run here.
use serde_json::{json, Value};
use std::{
    fs,
    path::{Path, PathBuf},
    sync::{Mutex, OnceLock},
};
static ACCESS: OnceLock<Mutex<()>> = OnceLock::new();
fn linked(m: &fs::Metadata) -> bool {
    #[cfg(windows)]
    {
        use std::os::windows::fs::MetadataExt;
        if m.file_attributes() & 0x400 != 0 {
            return true;
        }
    }
    m.file_type().is_symlink()
}
fn root(v: &Value) -> Result<PathBuf, String> {
    let path = Path::new(
        v["path"]
            .as_str()
            .filter(|s| !s.is_empty())
            .ok_or("engine_path")?,
    );
    fs::create_dir_all(path).map_err(|_| "engine_directory")?;
    let path = path.canonicalize().map_err(|_| "engine_directory")?;
    if path.parent().is_none() || !path.is_dir() {
        return Err("engine_directory".into());
    }
    path.canonicalize().map_err(|_| "engine_directory".into())
}
fn folder(v: &Value) -> Result<PathBuf, String> {
    let kind = v["kind"]
        .as_str()
        .filter(|s| matches!(*s, "ollama" | "comfy"))
        .ok_or("engine_kind")?;
    let path = root(v)?.join(kind);
    fs::create_dir_all(&path).map_err(|_| "engine_directory")?;
    let metadata = fs::symlink_metadata(&path).map_err(|_| "engine_directory")?;
    if linked(&metadata) || !metadata.is_dir() {
        return Err("engine_directory".into());
    }
    path.canonicalize().map_err(|_| "engine_directory".into())
}
fn component(name: &str) -> bool {
    name.starts_with("build-")
        && name.len() > 6
        && name.len() <= 160
        && name
            .bytes()
            .all(|c| c.is_ascii_alphanumeric() || b"_-".contains(&c))
}
fn pointer(v: &Value) -> Result<Value, String> {
    if !v.is_object() {
        return Err("engine_pointer".into());
    }
    for field in ["active", "previous"] {
        if field == "previous" && v[field].is_null() {
            continue;
        }
        let value = &v[field];
        if !value["directory"].as_str().is_some_and(component)
            || !value["version"].is_string()
            || !value["revision"].is_string()
        {
            return Err("engine_pointer".into());
        }
    }
    Ok(v.clone())
}
fn read(folder: &Path) -> Result<Value, String> {
    match crate::persistence::read(&folder.join("installation.json"))? {
        Some(value) => pointer(&value),
        None => Ok(Value::Null),
    }
}
fn build(folder: &Path, path: &Path) -> Result<PathBuf, String> {
    let meta = fs::symlink_metadata(path).map_err(|_| "engine_build_missing")?;
    if linked(&meta) || !meta.is_dir() {
        return Err("engine_build".into());
    }
    let path = path.canonicalize().map_err(|_| "engine_build")?;
    if path.parent() != Some(folder)
        || !path
            .file_name()
            .and_then(|s| s.to_str())
            .is_some_and(component)
    {
        return Err("engine_build".into());
    }
    Ok(path)
}
struct Partial(std::path::PathBuf);
impl Drop for Partial {
    fn drop(&mut self) {
        let _ = fs::remove_file(&self.0);
    }
}
fn import_component(v: &Value) -> Result<Value, String> {
    use std::io::Read;
    let folder = folder(v)?;
    let component = v["component"]
        .as_str()
        .filter(|s| {
            [
                "checkpoints",
                "diffusion_models",
                "text_encoders",
                "vae",
                "loras",
                "audio_encoders",
            ]
            .contains(s)
        })
        .ok_or("engine_component")?;
    let source = Path::new(v["source"].as_str().ok_or("engine_component")?);
    let extension = source
        .extension()
        .and_then(|s| s.to_str())
        .unwrap_or("")
        .to_ascii_lowercase();
    if !["safetensors", "gguf", "pt", "pth", "bin", "onnx"].contains(&extension.as_str()) {
        return Err("engine_component_format".into());
    }
    let canonical = source.canonicalize().map_err(|_| "engine_component_file")?;
    let mut input = crate::download_transport::open_file(&canonical, false, false)?;
    let before = crate::download_transport::file_stamp(&input)?;
    let size = before["bytes"]
        .as_u64()
        .filter(|n| *n <= i64::MAX as u64)
        .ok_or("engine_component_file")?;
    let mut directory = folder;
    for part in ["models", "models", component] {
        directory.push(part);
        match fs::create_dir(&directory) {
            Ok(()) => {}
            Err(e) if e.kind() == std::io::ErrorKind::AlreadyExists => {}
            Err(_) => return Err("engine_directory".into()),
        }
        let metadata = fs::symlink_metadata(&directory).map_err(|_| "engine_directory")?;
        if !metadata.is_dir() || linked(&metadata) {
            return Err("engine_directory".into());
        }
    }
    let _guard = crate::workspace::WriteGuard::acquire(&directory)?;
    let target = directory.join(source.file_name().ok_or("engine_component")?);
    match fs::symlink_metadata(&target) {
        Ok(_) => return Err("engine_component_exists".into()),
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => {}
        Err(_) => return Err("engine_component_file".into()),
    }
    if fs4::available_space(&directory)
        .ok()
        .is_some_and(|free| size > free.saturating_sub(64 * 1024 * 1024))
    {
        return Err("transfer_no_space".into());
    }
    let mut random = [0u8; 16];
    getrandom::getrandom(&mut random).map_err(|_| "engine_random")?;
    let path = directory.join(format!(
        ".zaskia-component-{:032x}.part",
        u128::from_be_bytes(random)
    ));
    let partial;
    let mut options = fs::OpenOptions::new();
    options.write(true).create_new(true);
    #[cfg(unix)]
    {
        use std::os::unix::fs::OpenOptionsExt;
        options.mode(0o600);
    }
    let mut output = options.open(&path).map_err(|_| "engine_component_file")?;
    partial = Partial(path);
    let copied = std::io::copy(&mut (&mut input).take(size), &mut output)
        .map_err(|_| "engine_component_file")?;
    if copied != size || crate::download_transport::file_stamp(&input)? != before {
        return Err("engine_component_changed".into());
    }
    output.sync_all().map_err(|_| "engine_component_file")?;
    drop(output);
    if fs::symlink_metadata(&target).is_ok() {
        return Err("engine_component_exists".into());
    }
    fs::rename(&partial.0, &target).map_err(|_| "engine_component_file")?;
    Ok(json!(crate::workspace::display(&target)?))
}
pub fn dispatch(v: &Value) -> Result<Value, String> {
    let _guard = ACCESS
        .get_or_init(|| Mutex::new(()))
        .lock()
        .map_err(|_| "engine_lock")?;
    match v["op"].as_str() {
        Some("engineStorage.importComponent") => import_component(v),
        Some("engineStorage.removeArchive") => {
            let folder = folder(v)?;
            let directory = build(
                &folder,
                Path::new(v["build"].as_str().ok_or("engine_build")?),
            )?;
            let archive = directory.join("engine.tar.zst");
            if crate::download_transport::regular_metadata(&archive)?.is_none() {
                return Ok(json!(false));
            }
            fs::remove_file(archive).map_err(|_| "engine_cleanup")?;
            Ok(json!(true))
        }
        Some("engineStorage.root") => Ok(json!(crate::workspace::display(&root(v)?)?)),
        Some("engineStorage.folder") => Ok(json!(crate::workspace::display(&folder(v)?)?)),
        Some("engineStorage.read") => read(&folder(v)?),
        Some("engineStorage.createBuild") => {
            let folder = folder(v)?;
            let mut random = [0u8; 16];
            getrandom::getrandom(&mut random).map_err(|_| "engine_random")?;
            let path = folder.join(format!("build-{:032x}", u128::from_be_bytes(random)));
            let builder = fs::DirBuilder::new();
            #[cfg(unix)]
            let builder = {
                use std::os::unix::fs::DirBuilderExt;
                let mut builder = builder;
                builder.mode(0o700);
                builder
            };
            builder.create(&path).map_err(|_| "engine_directory")?;
            Ok(json!(crate::workspace::display(&path)?))
        }
        Some("engineStorage.publish") => {
            let folder = folder(v)?;
            let data = pointer(&v["data"])?;
            let current = read(&folder)?;
            if current["active"] != data["previous"] {
                return Err("engine_changed".into());
            }
            build(
                &folder,
                &folder.join(
                    data["active"]["directory"]
                        .as_str()
                        .ok_or("engine_pointer")?,
                ),
            )?;
            crate::persistence::write(&folder.join("installation.json"), &data)
        }
        Some("engineStorage.rollback") => {
            let folder = folder(v)?;
            let data = read(&folder)?;
            if !data["previous"].is_object() {
                return Err("engine_no_previous".into());
            }
            build(
                &folder,
                &folder.join(
                    data["previous"]["directory"]
                        .as_str()
                        .ok_or("engine_pointer")?,
                ),
            )?;
            crate::persistence::write(
                &folder.join("installation.json"),
                &json!({"active":data["previous"],"previous":data["active"]}),
            )
        }
        Some("engineStorage.discardBuild") => {
            let folder = folder(v)?;
            let path = Path::new(v["build"].as_str().ok_or("engine_build")?);
            if !path.exists() {
                return Ok(json!(false));
            }
            let path = build(&folder, path)?;
            let data = read(&folder)?;
            let name = path
                .file_name()
                .and_then(|s| s.to_str())
                .ok_or("engine_build")?;
            if ["active", "previous"]
                .iter()
                .any(|field| data[*field]["directory"] == name)
            {
                return Err("engine_build_active".into());
            }
            fs::remove_dir_all(path).map_err(|_| "engine_cleanup")?;
            Ok(json!(true))
        }
        Some("engineStorage.startPlan") => {
            let folder = folder(v)?;
            let data = read(&folder)?;
            let name = data["active"]["directory"]
                .as_str()
                .ok_or("engine_missing")?;
            let active = build(&folder, &folder.join(name))?;
            let models = folder.join("models");
            fs::create_dir_all(&models).map_err(|_| "engine_directory")?;
            let metadata = fs::symlink_metadata(&models).map_err(|_| "engine_directory")?;
            if linked(&metadata) || !metadata.is_dir() {
                return Err("engine_directory".into());
            }
            let socket = std::net::TcpListener::bind((std::net::Ipv4Addr::LOCALHOST, 0))
                .map_err(|_| "engine_port")?;
            let port = socket.local_addr().map_err(|_| "engine_port")?.port();
            drop(socket);
            let address = format!("http://127.0.0.1:{port}");
            let ollama = v["kind"] == "ollama";
            let executable = if ollama {
                active.join("bin/ollama")
            } else {
                active.join("venv/bin/python")
            };
            let arguments = if ollama {
                json!(["serve"])
            } else {
                json!([
                    active.join("source/main.py"),
                    "--cpu",
                    "--listen",
                    "127.0.0.1",
                    "--port",
                    port.to_string(),
                    "--disable-auto-launch",
                    "--base-directory",
                    models
                ])
            };
            Ok(
                json!({"address":address,"executable":executable,"arguments":arguments,"cwd":active,
                "environment":{"OLLAMA_HOST":format!("127.0.0.1:{port}"),"OLLAMA_MODELS":models},
                "readyPath":if ollama{"/api/tags"}else{"/system_stats"}}),
            )
        }
        Some("engineStorage.validateTarListing") => {
            let listing = v["listing"]
                .as_str()
                .filter(|s| s.len() <= 4_000_000)
                .ok_or("engine_archive_limit")?;
            for (index, line) in listing.lines().filter(|s| !s.is_empty()).enumerate() {
                if index >= 20000 {
                    return Err("engine_archive_limit".into());
                }
                if !line.as_bytes().first().is_some_and(|c| b"-dlh".contains(c)) {
                    return Err("engine_archive_entry".into());
                }
                let link = line
                    .rsplit_once(" -> ")
                    .map(|(_, s)| s)
                    .or_else(|| line.rsplit_once(" link to ").map(|(_, s)| s));
                if link.is_some_and(|s| s.starts_with('/') || s.split('/').any(|s| s == "..")) {
                    return Err("engine_archive_link".into());
                }
            }
            Ok(json!(true))
        }
        Some("engineStorage.comfyPlan") => {
            if v["kind"] != "comfy" {
                return Err("engine_kind".into());
            }
            let folder = folder(v)?;
            let path = build(
                &folder,
                Path::new(v["build"].as_str().ok_or("engine_build")?),
            )?;
            let revision = v["revision"]
                .as_str()
                .filter(|s| {
                    s.len() == 40
                        && s.bytes()
                            .all(|c| c.is_ascii_digit() || (b'a'..=b'f').contains(&c))
                })
                .ok_or("engine_revision")?;
            let path = crate::workspace::display(&path)?;
            let source = format!("{path}/source");
            let python = format!("{path}/venv/bin/python");
            Ok(json!([
                {"executable":"git","arguments":["init","source"],"cwd":path,"status":"Preparando ComfyUI"},
                {"executable":"git","arguments":["remote","add","origin","https://github.com/Comfy-Org/ComfyUI.git"],"cwd":source},
                {"executable":"git","arguments":["fetch","--depth","1","origin",revision],"cwd":source},
                {"executable":"git","arguments":["checkout","--detach","FETCH_HEAD"],"cwd":source},
                {"executable":"python3","arguments":["-m","venv",format!("{path}/venv")],"cwd":path},
                {"executable":python,"arguments":["-m","pip","install","torch","torchvision","torchaudio","--index-url","https://download.pytorch.org/whl/cpu"],"cwd":path,"status":"Instalando dependencias de CPU"},
                {"executable":python,"arguments":["-m","pip","install","-r",format!("{source}/requirements.txt")],"cwd":path},
                {"executable":python,"arguments":[format!("{source}/main.py"),"--help"],"cwd":path}
            ]))
        }
        _ => Err("unknown_operation".into()),
    }
}
