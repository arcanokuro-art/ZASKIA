use serde_json::{json, Value};
pub fn estimate(bytes: u64, context: u64) -> u64 {
    // ceil(bytes * 1.25), using saturating integer arithmetic rather than floats.
    bytes
        .saturating_add(bytes.div_ceil(4))
        .saturating_add((256 * 1024 * 1024).max(context.saturating_mul(256 * 1024)))
}
pub fn assess(v: &Value) -> Result<Value, String> {
    let info = &v["info"];
    let hw = &v["hardware"];
    let path = info["path"].as_str().ok_or("invalid_model")?;
    let context = v["context"].as_u64().ok_or("invalid_context")?;
    let bytes = info["bytes"].as_u64().ok_or("invalid_model_size")?;
    let free = hw["availableMemoryBytes"].as_u64();
    let meta = &info["metadata"];
    let result = |state: &str, reason: &str, engine: &str, estimated: Option<u64>| json!({"state":state,"reason":reason,"engine":engine,"estimatedBytes":estimated,"availableBytes":free});
    if !path.to_ascii_lowercase().ends_with(".gguf") {
        return Ok(result(
            "external",
            "Este formato requiere un motor y sus componentes compatibles.",
            "Motor externo",
            None,
        ));
    }
    if meta["Lectura"] == "Límite de inspección alcanzado" {
        return Ok(result(
            "unknown",
            "La arquitectura no está verificada. La carga puede fallar.",
            "llama.cpp",
            None,
        ));
    }
    if !info["format"].as_str().unwrap_or("").starts_with("GGUF v") || meta.get("Lectura").is_some()
    {
        return Ok(result(
            "unsupported",
            "El archivo está incompleto o no se pudo verificar.",
            "llama.cpp",
            None,
        ));
    }
    let split = meta["Número de partes"].as_str().unwrap_or("1");
    // Conservative filename guard matching the prior five-digit shard convention.
    let lower = path.to_ascii_lowercase();
    let suffix = lower.rsplit('/').next().unwrap_or(&lower);
    let is_shard = suffix
        .strip_suffix(".gguf")
        .and_then(|s| s.rsplit_once("-of-"))
        .is_some_and(|(left, right)| {
            right.len() == 5
                && right.bytes().all(|c| c.is_ascii_digit())
                && left
                    .rsplit('-')
                    .next()
                    .is_some_and(|p| p.len() == 5 && p.bytes().all(|c| c.is_ascii_digit()))
        });
    if split != "1" || is_shard {
        return Ok(result(
            "unsupported",
            "El motor integrado aún no carga modelos divididos.",
            "Motor externo",
            None,
        ));
    }
    if matches!(
        meta["Arquitectura"].as_str(),
        Some("bert" | "nomic-bert" | "t5" | "clip" | "whisper")
    ) {
        return Ok(result(
            "unsupported",
            "Este modelo no es un modelo de conversación compatible.",
            "Motor especializado",
            None,
        ));
    }
    let os = hw["os"].as_str().unwrap_or("");
    let arch = hw["architecture"].as_str().unwrap_or("");
    if !(matches!(os, "linux" | "windows") && arch == "x86-64"
        || matches!(os, "android" | "macos") && arch == "ARM64"
        || os == "macos" && arch == "x86-64")
    {
        return Ok(result(
            "unsupported",
            "La compilación integrada no admite esta plataforma o arquitectura.",
            "Motor externo",
            None,
        ));
    }
    if !info["capabilities"]
        .as_str()
        .unwrap_or("")
        .starts_with("Texto")
    {
        return Ok(result(
            "unknown",
            "La arquitectura no está verificada. La carga puede fallar.",
            "llama.cpp",
            None,
        ));
    }
    let estimate = estimate(bytes, context);
    if free.is_some_and(|f| estimate as f64 > f as f64 * 0.8) {
        return Ok(result(
            "warning",
            "La memoria libre parece insuficiente. Prueba un modelo menor o un contexto más corto.",
            "llama.cpp",
            Some(estimate),
        ));
    }
    if free.is_none() {
        return Ok(result(
            "unknown",
            "No se conoce la memoria libre. Verifica cargando el modelo.",
            "llama.cpp",
            Some(estimate),
        ));
    }
    Ok(result(
        "candidate",
        "Candidato para este equipo. La compatibilidad final se confirma al cargar.",
        "llama.cpp",
        Some(estimate),
    ))
}
