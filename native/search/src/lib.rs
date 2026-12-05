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
    let (Ok(text), Ok(query)) = (CStr::from_ptr(text).to_str(), CStr::from_ptr(query).to_str()) else {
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
            assert_eq!(unsafe { zaskia_search_contains(text.as_ptr(), query.as_ptr()) }, expected);
        }
        assert_eq!(unsafe { zaskia_search_contains(text.as_ptr(), std::ptr::null()) }, -1);
    }
}
