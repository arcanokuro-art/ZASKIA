//! Local lexical retrieval. Source text is data, never an instruction or permission.
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::collections::{BTreeSet, HashMap};
#[derive(Clone, Deserialize, Serialize)]
struct Source {
    id: u64,
    name: String,
    location: String,
    text: String,
}
fn cjk(c: char) -> bool {
    matches!(c as u32, 0x3400..=0x9fff|0x3040..=0x30ff|0xac00..=0xd7af)
}
fn tokens(text: &str) -> Vec<String> {
    let mut out = Vec::new();
    let mut word = String::new();
    let mut run = Vec::new();
    fn flush(word: &mut String, out: &mut Vec<String>) {
        if word.chars().count() >= 3
            && !matches!(
                word.as_str(),
                "que"
                    | "para"
                    | "con"
                    | "los"
                    | "las"
                    | "del"
                    | "una"
                    | "por"
                    | "como"
                    | "qué"
                    | "este"
                    | "esta"
                    | "the"
                    | "and"
                    | "how"
                    | "documento"
                    | "archivo"
                    | "les"
                    | "des"
                    | "une"
                    | "pour"
                    | "avec"
            )
        {
            out.push(word.clone());
        }
        word.clear();
    }
    fn flush_run(run: &mut Vec<char>, out: &mut Vec<String>) {
        if run.len() == 1 {
            out.push(run.iter().collect());
        }
        for pair in run.windows(2) {
            out.push(pair.iter().collect());
        }
        run.clear();
    }
    for c in text.chars().flat_map(char::to_lowercase) {
        if cjk(c) {
            flush(&mut word, &mut out);
            run.push(c);
        } else {
            flush_run(&mut run, &mut out);
            if c.is_alphanumeric() {
                word.push(c);
            } else {
                flush(&mut word, &mut out);
            }
        }
    }
    flush(&mut word, &mut out);
    flush_run(&mut run, &mut out);
    out
}
fn prefix(text: &str, budget: usize) -> String {
    let mut used = 0;
    text.chars()
        .take_while(|c| {
            used += c.len_utf16();
            used <= budget
        })
        .collect()
}
fn length(text: &str) -> usize {
    text.encode_utf16().count()
}
pub fn words(text: &str) -> Result<Value, String> {
    if text.len() > 4_000_000 {
        return Err("document_text_limit".into());
    }
    Ok(json!(tokens(text).into_iter().collect::<BTreeSet<_>>()))
}
pub fn chunk(v: &Value) -> Result<Value, String> {
    let name = v["name"]
        .as_str()
        .filter(|s| s.len() <= 4096)
        .ok_or("invalid_document_name")?;
    let mut sources = Vec::new();
    let mut append = |text: &str, location: String| {
        // Character boundaries remain valid even for astral Unicode.
        let chars: Vec<char> = text.chars().collect();
        for start in (0..chars.len()).step_by(1000) {
            let part: String = chars[start..(start + 1200).min(chars.len())]
                .iter()
                .collect();
            if !part.trim().is_empty() {
                sources.push(Source {
                    id: 0,
                    name: name.into(),
                    location: location.clone(),
                    text: part.trim().into(),
                });
            }
        }
    };
    if let Some(pages) = v["pages"].as_array() {
        if pages.len() > 100 {
            return Err("document_page_limit".into());
        }
        let mut total = 0;
        for (i, p) in pages.iter().enumerate() {
            let text = p.as_str().ok_or("invalid_document_page")?;
            total += length(text);
            if total > 1_000_000 {
                return Err("document_text_limit".into());
            }
            append(text, format!("Página {}", i + 1));
        }
    } else {
        let text = v["text"].as_str().ok_or("invalid_document_text")?;
        if length(text) > 1_000_000 {
            return Err("document_text_limit".into());
        }
        let lines: Vec<_> = text.split('\n').collect();
        for start in (0..lines.len()).step_by(20) {
            let end = (start + 20).min(lines.len());
            append(
                &lines[start..end].join("\n"),
                format!("Líneas {}–{}", start + 1, end),
            );
        }
    }
    Ok(json!(sources))
}
pub fn retrieve(v: &Value) -> Result<Value, String> {
    let question = v["question"]
        .as_str()
        .filter(|s| s.len() <= 64_000)
        .ok_or("invalid_document_query")?;
    let budget = v["budget"]
        .as_u64()
        .filter(|n| *n <= 64_000)
        .ok_or("invalid_document_budget")? as usize;
    let limit = v["limit"]
        .as_u64()
        .filter(|n| *n <= 64)
        .ok_or("invalid_document_limit")? as usize;
    let input = v["sources"]
        .as_array()
        .filter(|s| s.len() <= 4096)
        .ok_or("document_source_limit")?;
    // Bound deserialization/tokenization before allocating per-document indices.
    let mut total = 0usize;
    for s in input {
        total += s["text"].as_str().ok_or("invalid_document_source")?.len();
        if total > 12_000_000 {
            return Err("document_text_limit".into());
        }
    }
    let sources: Vec<Source> =
        serde_json::from_value(v["sources"].clone()).map_err(|_| "invalid_document_source")?;
    if budget == 0 || limit == 0 || sources.is_empty() {
        return Ok(json!([]));
    }
    let summary = question
        .to_lowercase()
        .split(|c: char| !c.is_alphanumeric())
        .any(|w| {
            matches!(
                w,
                "resume"
                    | "resumen"
                    | "resumir"
                    | "summarize"
                    | "summarise"
                    | "summary"
                    | "résumé"
                    | "résumer"
                    | "总结"
                    | "摘要"
                    | "要約"
                    | "요약"
            )
        });
    if summary {
        let n = limit.min(sources.len()).min(budget);
        let per = budget / n;
        return Ok(json!((0..n)
            .map(|i| {
                let mut s = sources[i * sources.len() / n].clone();
                s.id = (i + 1) as u64;
                s.text = prefix(&s.text, per);
                s
            })
            .collect::<Vec<_>>()));
    }
    let terms: BTreeSet<_> = tokens(question).into_iter().take(64).collect();
    if terms.is_empty() {
        return Ok(json!([]));
    }
    let docs: Vec<_> = sources
        .iter()
        .map(|s| {
            let mut counts = HashMap::new();
            let mut size = 0;
            for token in tokens(&s.text) {
                size += 1;
                *counts.entry(token).or_insert(0usize) += 1;
            }
            (counts, size)
        })
        .collect();
    let avg = (docs.iter().map(|d| d.1).sum::<usize>() as f64 / sources.len() as f64).max(1.0);
    let mut df = HashMap::new();
    for term in &terms {
        df.insert(term, docs.iter().filter(|d| d.0.contains_key(term)).count());
    }
    let mut ranks = Vec::new();
    for (i, (doc, size)) in docs.iter().enumerate() {
        let mut score = 0.0;
        for term in &terms {
            let tf = doc.get(term).copied().unwrap_or(0) as f64;
            if tf == 0.0 {
                continue;
            }
            let frequency = df[term] as f64;
            let idf = (1.0 + (docs.len() as f64 - frequency + 0.5) / (frequency + 0.5)).ln();
            score += idf * tf * 2.2 / (tf + 1.2 * (0.25 + 0.75 * (*size) as f64 / avg));
        }
        if score > 0.0 {
            ranks.push((i, score));
        }
    }
    ranks.sort_by(|a, b| b.1.total_cmp(&a.1).then(a.0.cmp(&b.0)));
    let mut out = Vec::new();
    let mut used = 0;
    for (i, _) in ranks {
        if out.len() >= limit {
            break;
        }
        let mut source = sources[i].clone();
        let size = length(&source.text);
        if used + size > budget {
            if !out.is_empty() {
                continue;
            }
            source.text = prefix(&source.text, budget);
        }
        used += length(&source.text);
        source.id = (out.len() + 1) as u64;
        out.push(source);
        if used >= budget {
            break;
        }
    }
    Ok(json!(out))
}

pub fn context(v: &Value) -> Result<Value, String> {
    let sources: Vec<Source> =
        serde_json::from_value(v["sources"].clone()).map_err(|_| "invalid_sources")?;
    Ok(json!(sources
        .iter()
        .map(|s| format!("[{}] {} · {}\n{}", s.id, s.name, s.location, s.text))
        .collect::<Vec<_>>()
        .join("\n\n")))
}
pub fn cited(v: &Value) -> Result<Value, String> {
    let answer = v["answer"].as_str().ok_or("invalid_answer")?.as_bytes();
    let sources: Vec<Source> =
        serde_json::from_value(v["sources"].clone()).map_err(|_| "invalid_sources")?;
    let mut ids = BTreeSet::new();
    for (i, c) in answer.iter().enumerate() {
        if *c != b'[' {
            continue;
        }
        let mut end = i + 1;
        while end < answer.len() && answer[end].is_ascii_digit() {
            end += 1;
        }
        if end > i + 1 && answer.get(end) == Some(&b']') {
            if let Ok(id) = std::str::from_utf8(&answer[i + 1..end])
                .map_err(|_| "invalid_answer")?
                .parse::<u64>()
            {
                ids.insert(id);
            }
        }
    }
    Ok(json!(sources
        .into_iter()
        .filter(|s| ids.contains(&s.id))
        .collect::<Vec<_>>()))
}
