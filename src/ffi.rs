//! Stable C ABI for the PAPPL Printer Application.
//!
//! A single opaque job owns a ZjStream writer. PAPPL supplies one monochrome
//! page at a time; the completed job buffer is handed back to the C transport.

use crate::zjs::{self, JobOptions, PageInfo, Writer};
use std::{
    ffi::c_void,
    panic::{catch_unwind, AssertUnwindSafe},
    slice,
};

struct FfiJob {
    writer: Writer<Vec<u8>>,
}

/// Create a new ZjStream job. Returns NULL for invalid options or allocation failure.
#[no_mangle]
pub extern "C" fn hp1020_job_create(density: u32, economode: bool) -> *mut c_void {
    catch_unwind(AssertUnwindSafe(|| {
        if !(1..=5).contains(&density) {
            return std::ptr::null_mut();
        }
        let options = JobOptions {
            density,
            economode,
            timestamp: crate::timestamp(),
        };
        match Writer::start(Vec::new(), options) {
            Ok(writer) => Box::into_raw(Box::new(FfiJob { writer })).cast(),
            Err(_) => std::ptr::null_mut(),
        }
    }))
    .unwrap_or(std::ptr::null_mut())
}

/// Append one 1-bit, MSB-first monochrome page. paper is a Windows DEVMODE paper code.
#[no_mangle]
pub unsafe extern "C" fn hp1020_job_add_page(
    handle: *mut c_void,
    bitmap: *const u8,
    bitmap_len: usize,
    width: u32,
    height: u32,
    stride: usize,
    paper: u32,
    resolution: u32,
) -> i32 {
    if handle.is_null() || bitmap.is_null() || width == 0 || height == 0 || resolution == 0 {
        return -1;
    }

    catch_unwind(AssertUnwindSafe(|| {
        let row_bytes = (width as usize).saturating_add(7) / 8;
        if stride < row_bytes {
            return -2;
        }
        let required = match (height as usize - 1)
            .checked_mul(stride)
            .and_then(|n| n.checked_add(row_bytes))
        {
            Some(n) if n <= bitmap_len => n,
            _ => return -3,
        };
        let _ = required;
        let data = slice::from_raw_parts(bitmap, bitmap_len);
        let page = PageInfo {
            width,
            height,
            paper,
            copies: 1,
            resolution,
        };
        let job = &mut *handle.cast::<FfiJob>();
        match job.writer.page(&page, data, stride) {
            Ok(()) => 0,
            Err(_) => -4,
        }
    }))
    .unwrap_or(-5)
}

/// Finish the job and return an owned byte buffer. The caller must release it with
/// hp1020_buffer_free. On success, *length receives the exact number of bytes.
#[no_mangle]
pub unsafe extern "C" fn hp1020_job_finish(
    handle: *mut c_void,
    length: *mut usize,
) -> *mut u8 {
    if handle.is_null() || length.is_null() {
        return std::ptr::null_mut();
    }

    catch_unwind(AssertUnwindSafe(|| {
        let job = Box::from_raw(handle.cast::<FfiJob>());
        match job.writer.finish() {
            Ok(bytes) => {
                let boxed = bytes.into_boxed_slice();
                *length = boxed.len();
                Box::into_raw(boxed).cast::<u8>()
            }
            Err(_) => {
                *length = 0;
                std::ptr::null_mut()
            }
        }
    }))
    .unwrap_or(std::ptr::null_mut())
}

/// Destroy a job that has not been finished.
#[no_mangle]
pub unsafe extern "C" fn hp1020_job_destroy(handle: *mut c_void) {
    if !handle.is_null() {
        drop(Box::from_raw(handle.cast::<FfiJob>()));
    }
}

/// Release a buffer returned by hp1020_job_finish.
#[no_mangle]
pub unsafe extern "C" fn hp1020_buffer_free(buffer: *mut u8, length: usize) {
    if !buffer.is_null() {
        let raw = std::ptr::slice_from_raw_parts_mut(buffer, length);
        drop(Box::from_raw(raw));
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn c_abi_job_round_trip() {
        let handle = hp1020_job_create(3, false);
        assert!(!handle.is_null());
        let bitmap = [0x80u8];
        let status = unsafe {
            hp1020_job_add_page(handle, bitmap.as_ptr(), bitmap.len(), 1, 1, 1, 9, 600)
        };
        assert_eq!(status, 0);
        let mut length = 0usize;
        let output = unsafe { hp1020_job_finish(handle, &mut length) };
        assert!(!output.is_null());
        assert!(length > 64);
        let bytes = unsafe { slice::from_raw_parts(output, length) };
        assert!(bytes.windows(4).any(|w| w == b"JZJZ"));
        unsafe { hp1020_buffer_free(output, length) };
    }

    #[test]
    fn rejects_invalid_page_stride() {
        let handle = hp1020_job_create(3, false);
        let bitmap = [0u8];
        let status = unsafe {
            hp1020_job_add_page(handle, bitmap.as_ptr(), bitmap.len(), 16, 1, 1, 9, 600)
        };
        assert_eq!(status, -2);
        unsafe { hp1020_job_destroy(handle) };
    }
}
