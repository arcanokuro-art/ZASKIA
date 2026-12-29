//! Windows process lifetime guard. No breakaway or fallback to an unowned engine.
#[cfg(windows)]
mod platform {
    use std::{
        mem::size_of,
        os::windows::io::{AsRawHandle, FromRawHandle, OwnedHandle},
        process::Child,
    };
    use windows_sys::Win32::System::JobObjects::{
        AssignProcessToJobObject, CreateJobObjectW, JobObjectExtendedLimitInformation,
        SetInformationJobObject, JOBOBJECT_EXTENDED_LIMIT_INFORMATION,
        JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE, JOB_OBJECT_LIMIT_PROCESS_MEMORY,
    };
    pub type Job = OwnedHandle;
    pub fn create() -> Result<Job, String> {
        create_limited(0)
    }
    pub fn create_limited(memory: usize) -> Result<Job, String> {
        // SAFETY: unnamed, non-inheritable handle. OwnedHandle closes it exactly once.
        let handle = unsafe { CreateJobObjectW(std::ptr::null(), std::ptr::null()) };
        if handle.is_null() {
            return Err("native_job_create_failed".into());
        }
        let job = unsafe { OwnedHandle::from_raw_handle(handle) };
        let mut info: JOBOBJECT_EXTENDED_LIMIT_INFORMATION = unsafe { std::mem::zeroed() };
        info.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
        if memory > 0 {
            info.BasicLimitInformation.LimitFlags |= JOB_OBJECT_LIMIT_PROCESS_MEMORY;
            info.ProcessMemoryLimit = memory;
        }
        let ok = unsafe {
            SetInformationJobObject(
                handle,
                JobObjectExtendedLimitInformation,
                &info as *const _ as *const _,
                size_of::<JOBOBJECT_EXTENDED_LIMIT_INFORMATION>() as u32,
            )
        };
        if ok == 0 {
            return Err("native_job_configure_failed".into());
        }
        Ok(job)
    }
    pub fn attach(job: &Job, child: &Child) -> Result<(), String> {
        // SAFETY: both handles remain owned and valid for this call.
        let ok = unsafe { AssignProcessToJobObject(job.as_raw_handle(), child.as_raw_handle()) };
        if ok == 0 {
            return Err("native_job_assign_failed".into());
        }
        Ok(())
    }
}
#[cfg(not(windows))]
mod platform {
    pub struct Job;
    pub fn create() -> Result<Job, String> {
        Ok(Job)
    }
    pub fn create_limited(_: usize) -> Result<Job, String> {
        Ok(Job)
    }
    pub fn attach(_: &Job, _: &std::process::Child) -> Result<(), String> {
        Ok(())
    }
}
pub use platform::*;
