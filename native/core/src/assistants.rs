use serde_json::{json, Value};
use std::{collections::HashSet, path::Path};
pub fn defaults() -> Value {
    json!([
{"id":"study","name":"Estudiar","instructions":"Eres un tutor paciente. Explica con ejemplos y comprueba la comprensión. Distingue hechos, hipótesis y dudas. No inventes fuentes.","temperature":0.7},
{"id":"write","name":"Escribir","instructions":"Ayuda a escribir y revisar textos. Respeta el tono solicitado y conserva el significado. Pregunta por datos esenciales que falten. No inventes hechos.","temperature":0.8},
{"id":"code","name":"Programar","instructions":"Ayuda a programar. Explica supuestos, propone cambios concretos y distingue código probado de propuestas. No afirmes haber ejecutado herramientas.","temperature":0.2}])
}
pub fn validate(v: &Value) -> Result<Value, String> {
    let items = v.as_array().ok_or("invalid_assistants")?;
    let mut ids = HashSet::new();
    let mut out = Vec::new();
    for p in items {
        let id = p["id"].as_str().ok_or("invalid_assistant_id")?;
        let name = p["name"].as_str().ok_or("invalid_assistant_name")?;
        let instructions = p["instructions"]
            .as_str()
            .ok_or("invalid_assistant_instructions")?;
        if !ids.insert(id)
            || name.trim().is_empty()
            || name.encode_utf16().count() > 80
            || instructions.encode_utf16().count() > 8000
        {
            return Err("invalid_assistant_profile".into());
        }
        let temperature = if p["temperature"].is_null() {
            0.7
        } else {
            p["temperature"]
                .as_f64()
                .ok_or("invalid_assistant_temperature")?
        }
        .clamp(0.0, 2.0);
        out.push(
            json!({"id":id,"name":name,"instructions":instructions,"temperature":temperature}),
        );
    }
    Ok(json!(out))
}
pub fn read(path: &Path) -> Result<Value, String> {
    validate(&crate::persistence::read(path)?.unwrap_or_else(defaults))
}
pub fn save(path: &Path, v: &Value) -> Result<Value, String> {
    crate::persistence::write(path, &validate(v)?)
}
pub fn merge(existing: &Value, incoming: &Value) -> Result<Value, String> {
    let mut out = validate(existing)?.as_array().unwrap().clone();
    for mut item in validate(incoming)?.as_array().unwrap().clone() {
        if out.contains(&item) {
            continue;
        }
        let id = item["id"].as_str().unwrap().to_owned();
        let mut n = 1;
        while out.iter().any(|p| p["id"] == item["id"]) {
            if out.contains(&item) {
                break;
            }
            item["id"] = json!(format!("{id}-restored-{n}"));
            n += 1;
        }
        if !out.contains(&item) {
            out.push(item);
        }
    }
    Ok(json!(out))
}
