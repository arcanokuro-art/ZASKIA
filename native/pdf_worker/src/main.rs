//! One owned, resource-bounded document per process; no network, scripts or attachments.
use serde_json::json;
use std::{
    fs::File,
    io::{Read, Write},
    path::Path,
    time::Duration,
};
const INPUT: u64 = 10 * 1024 * 1024;
const MEMORY: usize = 256 * 1024 * 1024;
#[cfg(unix)]
fn budget() -> Result<(), &'static str> {
    let limit = libc::rlimit {
        rlim_cur: MEMORY as libc::rlim_t,
        rlim_max: MEMORY as libc::rlim_t,
    };
    if unsafe { libc::setrlimit(libc::RLIMIT_AS, &limit) } != 0 {
        return Err("pdf_budget_unavailable");
    }
    Ok(())
}
#[cfg(windows)]
fn budget() -> Result<(), &'static str> {
    use windows_sys::Win32::System::JobObjects::{
        JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE, JOB_OBJECT_LIMIT_PROCESS_MEMORY,
        JOBOBJECT_EXTENDED_LIMIT_INFORMATION, JobObjectExtendedLimitInformation,
        QueryInformationJobObject,
    };
    let mut info: JOBOBJECT_EXTENDED_LIMIT_INFORMATION = unsafe { std::mem::zeroed() };
    let ok = unsafe {
        QueryInformationJobObject(
            std::ptr::null_mut(),
            JobObjectExtendedLimitInformation,
            &mut info as *mut _ as *mut _,
            std::mem::size_of_val(&info) as u32,
            std::ptr::null_mut(),
        )
    };
    if ok == 0
        || info.BasicLimitInformation.LimitFlags & JOB_OBJECT_LIMIT_PROCESS_MEMORY == 0
        || info.BasicLimitInformation.LimitFlags & JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE == 0
        || info.ProcessMemoryLimit == 0
        || info.ProcessMemoryLimit > MEMORY
    {
        return Err("pdf_budget_unavailable");
    }
    Ok(())
}
fn extract(path: &Path) -> Result<Vec<String>, &'static str> {
    let file = File::open(path).map_err(|_| "pdf_unreadable")?;
    let meta = file.metadata().map_err(|_| "pdf_unreadable")?;
    if !meta.is_file() || meta.len() > INPUT {
        return Err("pdf_input_limit");
    }
    let mut bytes = Vec::new();
    file.take(INPUT + 1)
        .read_to_end(&mut bytes)
        .map_err(|_| "pdf_unreadable")?;
    if bytes.len() as u64 > INPUT {
        return Err("pdf_input_limit");
    }
    let options = lopdf::LoadOptions {
        max_decompressed_size: Some(8 * 1024 * 1024),
        ..Default::default()
    };
    let document =
        lopdf::Document::load_mem_with_options(&bytes, options).map_err(|_| "pdf_invalid")?;
    if document.is_encrypted() {
        return Err("pdf_protected");
    }
    let mut pages = Vec::new();
    let mut characters = 0;
    for number in document.get_pages().keys().take(100) {
        let text = document
            .extract_text_with_limit(&[*number], 8 * 1024 * 1024)
            .map_err(|_| "pdf_invalid")?;
        characters += text.encode_utf16().count();
        if characters > 1_000_000 {
            return Err("pdf_text_limit");
        }
        pages.push(text);
    }
    Ok(pages)
}
fn run() -> Result<Vec<String>, &'static str> {
    let args: Vec<_> = std::env::args_os().collect();
    if args.len() != 3 || args[1] != "--owned" {
        return Err("pdf_owner_required");
    }
    // A stalled or orphaned parser never remains alive indefinitely.
    std::thread::spawn(|| {
        std::thread::sleep(Duration::from_secs(30));
        std::process::exit(124);
    });
    let mut start = [0];
    if std::io::stdin().read_exact(&mut start).is_err() || start[0] != 1 {
        return Err("pdf_owner_closed");
    }
    budget()?;
    std::thread::spawn(|| {
        let mut byte = [0];
        let _ = std::io::stdin().read(&mut byte);
        std::process::exit(125);
    });
    extract(Path::new(&args[2]))
}
fn main() {
    let result = run();
    let value = match &result {
        Ok(pages) => json!({"ok":true,"pages":pages}),
        Err(code) => json!({"ok":false,"error":code}),
    };
    let encoded = serde_json::to_vec(&value).unwrap_or_default();
    let _ = std::io::stdout().write_all(&encoded);
    let _ = std::io::stdout().flush();
    if result.is_err() {
        std::process::exit(1);
    }
}
