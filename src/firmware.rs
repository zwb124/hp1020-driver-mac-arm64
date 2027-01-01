//! HP LaserJet 1020 Apple ACL firmware download framing.
//!
//! This mirrors the ACL branch of foo2zjs' arm2hpdl: emit the PJL ACL
//! language selector, the 8-byte HP download header, the original ACL bytes,
//! and UEL. The ACL payload is bundled by the macOS installer from a pinned external source; its rights are separate from this GPL-licensed code.
use std::io;

const UEL: &[u8] = b"\x1b%-12345X";
const ENTER_ACL: &[u8] = b"\x1b%-12345X@PJL ENTER LANGUAGE=ACL\r\n";

/// Wrap an Apple hp1020.acl payload (20050309 + big-endian ELF) for download.
pub fn wrap_apple_acl(acl: &[u8]) -> io::Result<Vec<u8>> {
    if acl.len() < 8 || !acl.starts_with(b"20050309") {
        return Err(io::Error::new(
            io::ErrorKind::InvalidData,
            "not an Apple HP 1020 ACL firmware (expected 20050309 header)",
        ));
    }
    let payload_len = acl.len() - 8;
    let payload_len = u32::try_from(payload_len).map_err(|_| {
        io::Error::new(io::ErrorKind::InvalidData, "ACL firmware is too large")
    })?;

    let mut out = Vec::with_capacity(ENTER_ACL.len() + 8 + acl.len() + UEL.len());
    out.extend_from_slice(ENTER_ACL);
    out.extend_from_slice(&[0x00, 0xac, 0xc0, 0xde]);
    out.extend_from_slice(&payload_len.to_be_bytes());
    out.extend_from_slice(acl);
    out.extend_from_slice(UEL);
    Ok(out)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn wraps_apple_acl_with_hp_download_header() {
        let acl = b"20050309\x7fELFpayload";
        let wrapped = wrap_apple_acl(acl).unwrap();
        let header = b"\x00\xac\xc0\xde";
        let start = wrapped.windows(header.len()).position(|w| w == header).unwrap();
        assert_eq!(&wrapped[start + 4..start + 8], &(acl.len() as u32 - 8).to_be_bytes());
        assert_eq!(&wrapped[start + 8..start + 8 + acl.len()], acl);
        assert!(wrapped.ends_with(UEL));
        assert!(wrapped.starts_with(ENTER_ACL));
    }

    #[test]
    fn rejects_non_apple_firmware() {
        assert_eq!(wrap_apple_acl(b"not firmware").unwrap_err().kind(), io::ErrorKind::InvalidData);
    }
}
