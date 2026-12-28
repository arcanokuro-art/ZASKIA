//! Measured resources and conservative policy; unknown sensors remain unknown.
use serde_json::{json, Value};
use std::{collections::BTreeSet, io::Read};
const GIB: i64 = 1024 * 1024 * 1024;
fn architecture(abi: &str) -> &'static str {
    let abi = abi.to_ascii_lowercase();
    if abi.ends_with("_x64") {
        "x86-64"
    } else if abi.ends_with("_arm64") || abi.ends_with("_arm64e") {
        "ARM64"
    } else if abi.ends_with("_ia32") {
        "x86 (32-bit)"
    } else if abi.ends_with("_arm") {
        "ARM (32-bit)"
    } else {
        "unknown"
    }
}
fn supported(os: &str, abi: &str) -> bool {
    let arch = architecture(abi);
    matches!(
        (os, arch),
        ("linux" | "windows", "x86-64") | ("android" | "macos", "ARM64") | ("macos", "x86-64")
    )
}
fn number(text: Option<&str>) -> Option<i64> {
    text?.trim().parse().ok()
}
fn parse(v: &Value) -> Result<Value, String> {
    let system = v["system"].as_str().ok_or("hardware_system")?;
    let abi = v["abi"].as_str().ok_or("hardware_abi")?;
    let logical = v["cores"].as_i64().ok_or("hardware_cores")?.max(1);
    let mut usable = logical;
    let mut total = None;
    let mut available = None;
    let mut limited = false;
    let mut processor = None;
    let mut features = BTreeSet::new();
    let file = |path: &str| v["files"][path].as_str();
    if system == "linux" || system == "android" {
        let memory = file("/proc/meminfo").unwrap_or("");
        let kb = |key: &str| {
            memory.lines().find_map(|line| {
                let fields: Vec<_> = line.split_whitespace().collect();
                if fields.len() >= 3 && fields[0] == key && fields[2] == "kB" {
                    number(Some(fields[1])).and_then(|n| n.checked_mul(1024))
                } else {
                    None
                }
            })
        };
        total = kb("MemTotal:");
        available = kb("MemAvailable:");
        for line in file("/proc/cpuinfo").unwrap_or("").lines() {
            let Some((key, value)) = line.split_once(':') else {
                continue;
            };
            let key = key.trim().to_ascii_lowercase();
            let value = value.trim();
            if processor.is_none()
                && !value.is_empty()
                && matches!(key.as_str(), "model name" | "hardware")
            {
                processor = Some(value.to_string());
            }
            if matches!(key.as_str(), "flags" | "features") {
                features.extend(value.split_whitespace().map(str::to_ascii_lowercase));
            }
        }
        if system == "linux" {
            if let Some(maximum) = number(file("/sys/fs/cgroup/memory.max"))
                .filter(|n| *n > 0 && total.is_none_or(|total| *n < total))
            {
                total = Some(maximum);
                limited = true;
                available = number(file("/sys/fs/cgroup/memory.current")).map(|used| {
                    available
                        .unwrap_or(maximum)
                        .min(maximum.saturating_sub(used).max(0))
                });
            }
            if let Some(quota) = file("/sys/fs/cgroup/cpu.max") {
                let parts: Vec<_> = quota.split_whitespace().collect();
                if parts.len() == 2 {
                    if let (Some(count), Some(period)) = (
                        number(Some(parts[0])).filter(|n| *n > 0),
                        number(Some(parts[1])).filter(|n| *n > 0),
                    ) {
                        usable = logical.min((count as u64).div_ceil(period as u64).max(1) as i64);
                    }
                }
            }
        }
        if let Some(soc) = v["soc"].as_str().filter(|s| !s.trim().is_empty()) {
            if system == "android" {
                processor = Some(soc.trim().into());
            }
        }
    }
    total = total.filter(|n| *n > 0);
    available = available.map(|n| n.clamp(0, total.unwrap_or(n).max(0)));
    let features = features
        .into_iter()
        .filter(|f| {
            [
                "sse4_2", "avx", "avx2", "avx512f", "fma", "neon", "asimd", "asimddp", "dotprod",
                "i8mm",
            ]
            .contains(&f.as_str())
        })
        .collect::<Vec<_>>();
    Ok(
        json!({"os":system,"abi":abi,"architecture":architecture(abi),"logicalCores":logical,"usableCores":usable,"processor":processor,"totalMemoryBytes":total,"availableMemoryBytes":available,"cpuFeatures":features,"memoryLimited":limited}),
    )
}
fn read(v: &Value) -> Result<Value, String> {
    let mut input = v.clone();
    let mut files = serde_json::Map::new();
    if matches!(v["system"].as_str(), Some("linux" | "android")) {
        for path in [
            "/proc/meminfo",
            "/proc/cpuinfo",
            "/sys/fs/cgroup/memory.max",
            "/sys/fs/cgroup/memory.current",
            "/sys/fs/cgroup/cpu.max",
        ] {
            let text = std::fs::File::open(path).ok().and_then(|file| {
                let mut bytes = Vec::new();
                file.take(1024 * 1024).read_to_end(&mut bytes).ok()?;
                Some(String::from_utf8_lossy(&bytes).to_string())
            });
            files.insert(path.into(), json!(text));
        }
    }
    input["files"] = json!(files);
    #[cfg(target_os = "android")]
    {
        use std::{
            process::{Command, Stdio},
            time::{Duration, Instant},
        };
        if let Ok(mut child) = Command::new("/system/bin/getprop")
            .arg("ro.soc.model")
            .stdin(Stdio::null())
            .stdout(Stdio::piped())
            .stderr(Stdio::null())
            .spawn()
        {
            let deadline = Instant::now() + Duration::from_secs(1);
            loop {
                match child.try_wait() {
                    Ok(Some(status)) => {
                        if status.success() {
                            if let Some(output) = child.stdout.take() {
                                let mut bytes = Vec::new();
                                let _ = output.take(256).read_to_end(&mut bytes);
                                input["soc"] = json!(String::from_utf8_lossy(&bytes).trim());
                            }
                        }
                        break;
                    }
                    Ok(None) if Instant::now() < deadline => {
                        std::thread::sleep(Duration::from_millis(10))
                    }
                    _ => {
                        let _ = child.kill();
                        let _ = child.wait();
                        break;
                    }
                }
            }
        }
    }
    parse(&input)
}
pub fn dispatch(v: &Value) -> Result<Value, String> {
    match v["op"].as_str() {
        Some("hardware.architecture") => Ok(json!(architecture(
            v["abi"].as_str().ok_or("hardware_abi")?
        ))),
        Some("hardware.supported") => Ok(json!(supported(
            v["system"].as_str().ok_or("hardware_system")?,
            v["abi"].as_str().ok_or("hardware_abi")?
        ))),
        Some("hardware.parse") => parse(v),
        Some("hardware.read") => read(v),
        Some("hardware.advice") => {
            let h = &v["hardware"];
            let available = h["availableMemoryBytes"].as_i64();
            let total = h["totalMemoryBytes"].as_i64();
            let budget = available
                .map(|n| (n as f64 * 0.55).floor() as i64)
                .or_else(|| total.map(|n| (n as f64 * 0.25).floor() as i64));
            let reference = available.or_else(|| total.map(|n| n / 2));
            let too_large = budget
                .zip(v["modelBytes"].as_i64())
                .is_some_and(|(budget, model)| model > budget);
            let context = if too_large {
                512
            } else {
                match reference {
                    None => 1024,
                    Some(n) if n < 2 * GIB => 512,
                    Some(n) if n < 4 * GIB => 1024,
                    Some(n) if n < 8 * GIB => 2048,
                    _ => 4096,
                }
            };
            let cores = h["usableCores"].as_i64().ok_or("hardware_cores")?;
            let mut threads = if h["os"] == "android" {
                cores / 2
            } else {
                cores - 1
            }
            .clamp(1, 4);
            if reference.is_some_and(|n| n < GIB) {
                threads = 1;
            }
            Ok(
                json!({"threads":threads,"context":context,"maxTokens":512.min(context/2),"weightBudgetBytes":budget,"memoryKnown":available.is_some(),"modelMayExceedBudget":too_large}),
            )
        }
        _ => Err("unknown_operation".into()),
    }
}
