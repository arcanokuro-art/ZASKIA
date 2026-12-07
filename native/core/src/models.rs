//! Bounded, read-only inspection. A container signature is not proof of inference support.
use serde_json::{json, Value};
use std::{
    collections::BTreeMap,
    fs::{self, File},
    io::{BufReader, Read, Seek, SeekFrom},
    path::Path,
};
const MAX_JSON: u64 = 4_000_000;
const MAX_META: u64 = 32_000_000;

type Meta = BTreeMap<String, String>;
fn fail(e: impl std::fmt::Display) -> String {
    format!("model_read: {e}")
}
fn json_file(path: &Path) -> Result<Value, String> {
    let f = File::open(path).map_err(fail)?;
    if f.metadata().map_err(fail)?.len() > MAX_JSON {
        return Err("metadata_limit".into());
    }
    serde_json::from_reader(f.take(MAX_JSON + 1)).map_err(fail)
}
struct Gguf {
    file: BufReader<File>,
    len: u64,
    pos: u64,
    ops: u64,
}
impl Gguf {
    fn bytes(&mut self, n: u64) -> Result<Vec<u8>, String> {
        self.advance(n)?;
        if n > MAX_JSON {
            return Err("metadata_limit".into());
        }
        let mut v = vec![0; n as usize];
        self.file.read_exact(&mut v).map_err(fail)?;
        Ok(v)
    }
    fn advance(&mut self, n: u64) -> Result<(), String> {
        self.ops += 1;
        self.pos = self.pos.checked_add(n).ok_or("metadata_limit")?;
        if self.pos > self.len {
            return Err("truncated_model".into());
        }
        if self.pos > MAX_META || self.ops > 2_000_000 {
            return Err("metadata_limit".into());
        }
        Ok(())
    }
    fn skip(&mut self, n: u64) -> Result<(), String> {
        self.advance(n)?;
        self.file.seek(SeekFrom::Start(self.pos)).map_err(fail)?;
        Ok(())
    }
    fn number(&mut self, n: u64) -> Result<u64, String> {
        let v = self.bytes(n)?;
        let mut b = [0; 8];
        b[..v.len()].copy_from_slice(&v);
        Ok(u64::from_le_bytes(b))
    }
    fn string(&mut self, keep: bool) -> Result<String, String> {
        let n = self.number(8)?;
        if keep {
            String::from_utf8(self.bytes(n)?).map_err(fail)
        } else {
            self.skip(n)?;
            Ok(String::new())
        }
    }
    fn value(&mut self, t: u64, keep: bool) -> Result<Option<String>, String> {
        if t == 8 {
            let s = self.string(keep)?;
            return Ok(keep.then_some(s));
        }
        if t == 9 {
            let sub = self.number(4)?;
            let n = self.number(8)?;
            if sub == 9 || n > 1_000_000 {
                return Err("invalid_array".into());
            }
            if sub == 8 {
                for _ in 0..n {
                    self.string(false)?;
                }
            } else {
                self.skip(n.checked_mul(width(sub)?).ok_or("metadata_limit")?)?;
            }
            return Ok(None);
        }
        let w = width(t)?;
        if !keep {
            self.skip(w)?;
            return Ok(None);
        }
        let v = self.number(w)?;
        let s = match t {
            1 => (v as i8).to_string(),
            3 => (v as i16).to_string(),
            5 => (v as i32).to_string(),
            6 => f32::from_bits(v as u32).to_string(),
            7 => (v != 0).to_string(),
            11 => (v as i64).to_string(),
            12 => f64::from_bits(v).to_string(),
            _ => v.to_string(),
        };
        Ok(Some(s))
    }
}
fn width(t: u64) -> Result<u64, String> {
    match t {
        0 | 1 | 7 => Ok(1),
        2 | 3 => Ok(2),
        4..=6 => Ok(4),
        10..=12 => Ok(8),
        _ => Err("unknown_metadata_type".into()),
    }
}
fn gguf(path: &Path, len: u64, meta: &mut Meta) -> Result<String, String> {
    let mut r = Gguf {
        file: BufReader::new(File::open(path).map_err(fail)?),
        len,
        pos: 0,
        ops: 0,
    };
    if r.bytes(4)? != b"GGUF" {
        return Err("invalid_gguf".into());
    }
    let v = r.number(4)?;
    if v != 2 && v != 3 {
        return Err("unknown_gguf_version".into());
    }
    meta.insert("Tensores".into(), r.number(8)?.to_string());
    let count = r.number(8)?;
    if count > 100000 {
        return Err("metadata_limit".into());
    }
    for _ in 0..count {
        let key = r.string(true)?;
        let t = r.number(4)?;
        let label = match key.as_str() {
            "general.name" => Some("Nombre del modelo"),
            "general.architecture" => Some("Arquitectura"),
            "general.size_label" => Some("Tamaño del modelo"),
            "general.finetune" => Some("Ajuste"),
            "general.file_type" => Some("Tipo de cuantización GGUF"),
            "general.license" => Some("Licencia"),
            "split.count" => Some("Número de partes"),
            _ => None,
        };
        if let Some(value) = r.value(t, label.is_some())? {
            meta.insert(label.unwrap().into(), value);
        }
    }
    Ok(format!("GGUF v{v}"))
}

pub fn inspect(path: &Path) -> Result<Value, String> {
    let stat = fs::metadata(path).map_err(fail)?;
    if stat.is_dir() {
        return package(path);
    }
    if !stat.is_file() {
        return Err("not_a_model_file".into());
    }
    let ext = path
        .extension()
        .and_then(|x| x.to_str())
        .unwrap_or("")
        .to_ascii_lowercase();
    let mut meta = Meta::new();
    let mut format = ext.to_ascii_uppercase();
    let mut capabilities = "Capacidades según el motor externo";
    let mut engine = "Motor externo";
    if ext == "gguf" {
        format = match gguf(path, stat.len(), &mut meta) {
            Ok(f) => f,
            Err(e) => {
                meta.insert(
                    "Lectura".into(),
                    if e == "metadata_limit" {
                        "Límite de inspección alcanzado"
                    } else {
                        "Metadatos incompletos o no reconocidos"
                    }
                    .into(),
                );
                "Archivo GGUF sin verificar".into()
            }
        };
        capabilities = "Por comprobar";
        engine = "Compatibilidad por comprobar";
        match meta.get("Arquitectura").map(String::as_str) {
            Some("bert" | "nomic-bert") => {
                capabilities = "Embeddings · requiere un motor de embeddings";
                engine = "El chat local no ejecuta embeddings";
            }
            Some(
                "llama" | "qwen2" | "qwen3" | "qwen3moe" | "gemma" | "gemma2" | "gemma3" | "phi2"
                | "phi3" | "mistral" | "gpt2" | "gptneox" | "falcon" | "starcoder" | "starcoder2"
                | "deepseek" | "deepseek2",
            ) => {
                capabilities = "Texto · arquitectura reconocida";
                engine = "llama.cpp · verificar cargando el modelo";
            }
            _ => {}
        }
        if meta.get("Número de partes").is_some_and(|s| s != "1") {
            engine = "Modelo dividido · carga pendiente de soporte";
        }
    }
    Ok(
        json!({"path":path.to_string_lossy(),"bytes":stat.len(),"format":format,"capabilities":capabilities,"engine":engine,"metadata":meta}),
    )
}
fn safe_child(root: &Path, name: &str) -> Result<std::path::PathBuf, String> {
    // Shards must stay immediate children. Never follow metadata outside the selected folder.
    if name.is_empty() || name.contains(['/', '\\', ':']) || name == "." || name == ".." {
        return Err("invalid_shard_path".into());
    }
    let p = root.join(name);
    if fs::symlink_metadata(&p)
        .map_err(fail)?
        .file_type()
        .is_symlink()
    {
        return Err("linked_model_component".into());
    }
    Ok(p)
}
fn package(root: &Path) -> Result<Value, String> {
    let config_path = safe_child(root, "config.json")?;
    let config = json_file(&config_path)?;
    let q = config
        .get("quantization_config")
        .or_else(|| config.get("quantization"));
    let method = q
        .and_then(|v| v["quant_method"].as_str())
        .unwrap_or("")
        .to_ascii_lowercase();
    let mut format = match method.as_str() {
        "exl2" => "EXL2",
        "exl3" => "EXL3",
        "awq" => "AWQ",
        "gptq" | "gptq_v2" => "GPTQ",
        _ if config
            .get("quantization")
            .is_some_and(|v| v["group_size"].is_number() && v["bits"].is_number()) =>
        {
            "MLX"
        }
        _ => "SAFETENSORS",
    };
    let mut weights = BTreeMap::new();
    // Indexes are advisory only; all referenced shards must exist, with bounded parsing.
    let index = root.join("model.safetensors.index.json");
    if index.exists() {
        let index = json_file(&safe_child(root, "model.safetensors.index.json")?)?;
        let map = index["weight_map"]
            .as_object()
            .ok_or("invalid_weight_index")?;
        for name in map.values() {
            let name = name.as_str().ok_or("invalid_weight_index")?;
            let p = safe_child(root, name)?;
            if !p.is_file() || p.extension().is_none_or(|e| e != "safetensors") {
                return Err("invalid_shard_path".into());
            }
            weights.insert(name.to_string(), p.metadata().map_err(fail)?.len());
        }
    } else {
        for (i, entry) in fs::read_dir(root).map_err(fail)?.enumerate() {
            if i >= 10000 {
                return Err("too_many_components".into());
            }
            let entry = entry.map_err(fail)?;
            if entry.path().extension().is_some_and(|e| e == "safetensors") {
                let name = entry.file_name().to_string_lossy().into_owned();
                let p = safe_child(root, &name)?;
                if p.is_file() {
                    weights.insert(name, p.metadata().map_err(fail)?.len());
                }
            }
        }
    }
    if weights.is_empty() {
        return Err("missing_model_weights".into());
    }
    let mut exl2 = false;
    let mut exl3 = false;
    // Inspect only headers, including quantized tensor names; never tensor payloads.
    let mut header_bytes = 0_u64;
    for name in weights.keys() {
        let p = safe_child(root, name)?;
        let mut f = File::open(&p).map_err(fail)?;
        let mut length = [0; 8];
        f.read_exact(&mut length).map_err(fail)?;
        let n = u64::from_le_bytes(length);
        header_bytes = header_bytes.checked_add(n).ok_or("metadata_limit")?;
        if header_bytes > MAX_META
            || n > MAX_JSON
            || n.checked_add(8).is_none_or(|n| n > weights[name])
        {
            return Err("invalid_safetensors_header".into());
        }
        let header: Value = serde_json::from_reader(f.take(n)).map_err(fail)?;
        let tensors = header.as_object().ok_or("invalid_safetensors_header")?;
        if tensors.len() > 100000 {
            return Err("metadata_limit".into());
        }
        let payload_bytes = weights[name] - n - 8;
        for (key, tensor) in tensors {
            if key == "__metadata__" {
                continue;
            }
            let offsets = tensor["data_offsets"]
                .as_array()
                .filter(|a| a.len() == 2)
                .ok_or("invalid_tensor_offsets")?;
            let start = offsets[0].as_u64().ok_or("invalid_tensor_offsets")?;
            let end = offsets[1].as_u64().ok_or("invalid_tensor_offsets")?;
            if start > end || end > payload_bytes {
                return Err("invalid_tensor_offsets".into());
            }
            if let Some(prefix) = key.strip_suffix(".q_weight") {
                exl2 |= tensors.contains_key(&format!("{prefix}.q_scale"));
            }
            if let Some(prefix) = key.strip_suffix(".trellis") {
                exl3 |= (tensors.contains_key(&format!("{prefix}.su"))
                    || tensors.contains_key(&format!("{prefix}.suh")))
                    && (tensors.contains_key(&format!("{prefix}.sv"))
                        || tensors.contains_key(&format!("{prefix}.svh")));
            }
        }
    }
    if exl2 && exl3 {
        return Err("ambiguous_quantization".into());
    }
    let detected = if exl3 {
        Some("EXL3")
    } else if exl2 {
        Some("EXL2")
    } else {
        None
    };
    if let Some(detected) = detected {
        if format != "SAFETENSORS" && format != detected {
            return Err("conflicting_quantization".into());
        }
        format = detected;
    }
    let tokenizer = ["tokenizer.json", "tokenizer.model"]
        .iter()
        .any(|n| safe_child(root, n).is_ok_and(|p| p.is_file()));
    let mut meta = Meta::new();
    meta.insert("Componentes".into(), weights.len().to_string());
    meta.insert("Contenedor".into(), "SAFETENSORS".into());
    meta.insert(
        "Verificación".into(),
        "Metadatos; la ejecución se confirma con el motor".into(),
    );
    if let Some(arch) = config["model_type"].as_str() {
        meta.insert("Arquitectura".into(), arch.into());
    }
    if !tokenizer {
        meta.insert("Lectura".into(), "Falta el tokenizador del modelo".into());
    }
    let engine = match format {
        "EXL2" => "ExLlamaV2",
        "EXL3" => "ExLlamaV3",
        "MLX" => "MLX LM",
        "AWQ" | "GPTQ" => "vLLM",
        _ => "Motor compatible con Safetensors",
    };
    // Metadata footprint only. Never deserialize tensor payloads into application RAM.
    let bytes: u64 = weights
        .values()
        .try_fold(0_u64, |a, b| a.checked_add(*b).ok_or("model_size_overflow"))?;
    Ok(
        json!({"path":root.to_string_lossy(),"bytes":bytes,"format":format,"capabilities":"Capacidades según el motor externo","engine":engine,"metadata":meta}),
    )
}
