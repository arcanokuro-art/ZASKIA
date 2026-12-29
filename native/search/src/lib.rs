use std::{ffi::c_char, ffi::CStr};

/// Returns 1 for a match, 0 otherwise, or -1 for invalid input.
///
/// # Safety
/// Both pointers must refer to readable NUL-terminated strings.
#[no_mangle]
pub unsafe extern "C" fn zaskia_search_contains(text: *const c_char, query: *const c_char) -> i32 {
    if text.is_null() || query.is_null() {
        return -1;
    }
    let (Ok(text), Ok(query)) = (
        CStr::from_ptr(text).to_str(),
        CStr::from_ptr(query).to_str(),
    ) else {
        return -1;
    };
    i32::from(text.contains(query))
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::ffi::CString;

    #[test]
    fn matches_unicode_and_handles_invalid_input() {
        let text = CString::new("edición del proyecto 日本語").unwrap();
        for (query, expected) in [("edición", 1), ("日本語", 1), ("", 1), ("archivo", 0)] {
            let query = CString::new(query).unwrap();
            assert_eq!(
                unsafe { zaskia_search_contains(text.as_ptr(), query.as_ptr()) },
                expected
            );
        }
        assert_eq!(
            unsafe { zaskia_search_contains(text.as_ptr(), std::ptr::null()) },
            -1
        );
    }
}

/// ABI 1 JSON envelope. Returned memory belongs to Rust and must be freed once.
/// # Safety
/// `input` must be a valid NUL-terminated UTF-8 string readable for the call.
#[no_mangle]
pub unsafe extern "C" fn zaskia_core_call(input: *const c_char) -> *mut c_char {
    use std::ffi::CString;
    let result = std::panic::catch_unwind(|| {
        if input.is_null() {
            return Err("null_request".to_string());
        }
        let text = CStr::from_ptr(input)
            .to_str()
            .map_err(|_| "invalid_utf8".to_string())?;
        if text.len() > 4_000_000 {
            return Err("request_limit".to_string());
        }
        let value = zaskia_core::parse_request(text)?;
        zaskia_core::dispatch(value)
    });
    let envelope = zaskia_core::envelope(result);
    CString::new(envelope).unwrap().into_raw()
}

/// # Safety
/// `value` is null or a pointer returned by zaskia_core_call, not yet freed.
#[no_mangle]
pub unsafe extern "C" fn zaskia_core_free(value: *mut c_char) {
    if !value.is_null() {
        drop(std::ffi::CString::from_raw(value));
    }
}

/// Private storage envelope: larger records, never agent decisions or tools.
/// # Safety
/// Same pointer/ownership contract as zaskia_core_call.
#[no_mangle]
pub unsafe extern "C" fn zaskia_storage_call(input: *const c_char) -> *mut c_char {
    use std::ffi::CString;
    let result = std::panic::catch_unwind(|| {
        if input.is_null() {
            return Err("null_request".to_string());
        }
        let text = CStr::from_ptr(input)
            .to_str()
            .map_err(|_| "invalid_utf8".to_string())?;
        if text.len() > 64 * 1024 * 1024 {
            return Err("storage_request_limit".into());
        }
        let value = zaskia_core::parse_request(text)?;
        if !matches!(
            value["op"].as_str(),
            Some(
                "projects.save"
                    | "catalog.save"
                    | "catalog.probe"
                    | "downloads.save"
                    | "backups.export"
                    | "backups.project"
                    | "downloadQueue.plan"
                    | "downloadQueue.restore"
                    | "modelStorage.deletePlan"
                    | "appFiles.writeText"
                    | "appFiles.writeBytes"
                    | "conversation.parse"
                    | "conversation.markdown"
            )
        ) {
            return Err("unsupported_storage_operation".into());
        }
        zaskia_core::dispatch(value)
    });
    CString::new(zaskia_core::envelope(result))
        .unwrap()
        .into_raw()
}
