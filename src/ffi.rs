//! Stable C ABI for the PAPPL Printer Application.
//!
//! A single opaque job owns a ZjStream writer. PAPPL supplies one monochrome
//! page at a time; the completed job buffer is handed back to the C transport.

use crate::zjs::{JobOptions, PageInfo, Writer};
use std::{
    ffi::{c_char, c_void, CStr},
    panic::{catch_unwind, AssertUnwindSafe},
    io::Write,
    net::{TcpStream, ToSocketAddrs},
    path::Path,
    slice,
    sync::{Mutex, OnceLock},
    thread,
    time::Duration,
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
    copies: u32,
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
            copies: copies.max(1),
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


/// Printer firmware remains resident until the printer controller is reset.
#[derive(Clone, Debug, PartialEq, Eq)]
struct PrinterKey { host: String, port: u16, acl_path: String }
static PRINTER_STATE: OnceLock<Mutex<Option<PrinterKey>>> = OnceLock::new();
fn printer_state() -> &'static Mutex<Option<PrinterKey>> { PRINTER_STATE.get_or_init(|| Mutex::new(None)) }

fn load_firmware_locked(host: &str, port: u16, acl_path: &str) -> i32 {
    let address = match (host, port).to_socket_addrs().ok().and_then(|mut a| a.next()) { Some(v) => v, None => return -2 };
    let acl = match std::fs::read(Path::new(acl_path)) { Ok(v) => v, Err(_) => return -3 };
    let firmware = match crate::firmware::wrap_apple_acl(&acl) { Ok(v) => v, Err(_) => return -4 };
    let mut socket = match TcpStream::connect_timeout(&address, Duration::from_secs(10)) { Ok(v) => v, Err(_) => return -5 };
    if socket.set_write_timeout(Some(Duration::from_secs(180))).is_err() || socket.write_all(&firmware).is_err() || socket.flush().is_err() || socket.shutdown(std::net::Shutdown::Write).is_err() { return -6; }
    drop(socket);
    // Pay the firmware boot delay only when initialization is actually needed.
    thread::sleep(Duration::from_secs(5));
    0
}

/// Force a firmware reload after a printer power cycle or controller reset.
#[no_mangle]
pub unsafe extern "C" fn hp1020_initialize_printer(host: *const c_char, port: u16, acl_path: *const c_char) -> i32 {
    if host.is_null() || acl_path.is_null() || port == 0 { return -1; }
    catch_unwind(AssertUnwindSafe(|| {
        let host = match CStr::from_ptr(host).to_str() { Ok(v) if !v.is_empty() => v, _ => return -1 };
        let acl_path = match CStr::from_ptr(acl_path).to_str() { Ok(v) if !v.is_empty() => v, _ => return -1 };
        let key = PrinterKey { host: host.to_owned(), port, acl_path: acl_path.to_owned() };
        let mut state = printer_state().lock().unwrap_or_else(|p| p.into_inner());
        *state = None;
        let status = load_firmware_locked(host, port, acl_path);
        if status == 0 { *state = Some(key); }
        status
    })).unwrap_or(-10)
}

/// Send a complete ZjStream job. Initialization and the entire stream are serialized.
#[no_mangle]
pub unsafe extern "C" fn hp1020_send_job(host: *const c_char, port: u16, acl_path: *const c_char, data: *const u8, length: usize) -> i32 {
    if host.is_null() || acl_path.is_null() || data.is_null() || length == 0 || port == 0 { return -1; }
    catch_unwind(AssertUnwindSafe(|| {
        let host = match CStr::from_ptr(host).to_str() { Ok(v) if !v.is_empty() => v, _ => return -1 };
        let acl_path = match CStr::from_ptr(acl_path).to_str() { Ok(v) if !v.is_empty() => v, _ => return -1 };
        let key = PrinterKey { host: host.to_owned(), port, acl_path: acl_path.to_owned() };
        let mut state = printer_state().lock().unwrap_or_else(|p| p.into_inner());
        if state.as_ref() != Some(&key) {
            let status = load_firmware_locked(host, port, acl_path);
            if status != 0 { *state = None; return status; }
            *state = Some(key);
        }
        let address = match (host, port).to_socket_addrs().ok().and_then(|mut a| a.next()) { Some(v) => v, None => { *state = None; return -2; } };
        let mut socket = match TcpStream::connect_timeout(&address, Duration::from_secs(10)) { Ok(v) => v, Err(_) => { *state = None; return -7; } };
        if socket.set_write_timeout(Some(Duration::from_secs(180))).is_err() { *state = None; return -8; }
        let job = slice::from_raw_parts(data, length);
        if socket.write_all(job).is_err() || socket.flush().is_err() || socket.shutdown(std::net::Shutdown::Write).is_err() { *state = None; return -9; }
        0
    })).unwrap_or(-10)
}

/// Wrap the HP 1020 ACL firmware for transport through PAPPL devices (USB or socket).
#[no_mangle]
pub unsafe extern "C" fn hp1020_wrap_acl(
    acl_path: *const c_char,
    output: *mut *mut u8,
    length: *mut usize,
) -> i32 {
    if acl_path.is_null() || output.is_null() || length.is_null() {
        return -1;
    }
    *output = std::ptr::null_mut();
    *length = 0;
    catch_unwind(AssertUnwindSafe(|| {
        let path = match CStr::from_ptr(acl_path).to_str() {
            Ok(v) if !v.is_empty() => v,
            _ => return -2,
        };
        let acl = match std::fs::read(Path::new(path)) {
            Ok(v) if !v.is_empty() => v,
            _ => return -3,
        };
        let wrapped = match crate::firmware::wrap_apple_acl(&acl) {
            Ok(v) => v,
            Err(_) => return -4,
        };
        let boxed = wrapped.into_boxed_slice();
        *length = boxed.len();
        *output = Box::into_raw(boxed).cast::<u8>();
        0
    })).unwrap_or(-5)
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
            hp1020_job_add_page(handle, bitmap.as_ptr(), bitmap.len(), 1, 1, 1, 9, 1, 600)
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
            hp1020_job_add_page(handle, bitmap.as_ptr(), bitmap.len(), 16, 1, 1, 9, 1, 600)
        };
        assert_eq!(status, -2);
        unsafe { hp1020_job_destroy(handle) };
    }
}
