# Changelog

## 0.4.0 (in development)

- Remove the fixed CM428 address from the application and installer.
- Add configurable RAW TCP/AppSocket destinations using PAPPL device URIs (for example, `socket://192.168.1.100:9100`).
- Build PAPPL with libusb support and bundle the ARM64 libusb runtime for local USB printer discovery and transport.
- Preserve the HP LaserJet 1020 raster conversion, JBIG1/ZjStream engine, and ACL firmware initialization.
- Enable PAPPL's local web administration interface for choosing/configuring a USB or network device.
- Keep the existing 0.3.8 release as the known-good hardware-tested baseline.
- Initialize a non-null PAPPL HTML footer to prevent localized setup-page requests from crashing in PAPPL 1.4.10.


## 0.3.8 — 2026-12-29

- Bumped the ARM64 Printer Application installer version to 0.3.8.
- Built against PAPPL 1.4.10 on an Apple Silicon macOS runner.
- CI validates the packaged application payload, dynamic library loading, service startup and local IPP smoke test.
- **Hardware validation:** user confirmed that 0.3.8 physically printed successfully on an Apple Silicon Mac through a UGREEN CM428 to an HP LaserJet 1020 Plus (2026-12-29).
- The legacy CUPS PPD/filter/backend driver remains a separate fallback and must not be removed as part of installing or upgrading the Printer Application.

Installer: `HP1020-Printer-Application-0.3.8-arm64.pkg`

SHA-256:

```text
9fea6bb400ed6be8c9d93ae138b9d870262b39f3cfaf8d858693b3ac8249be70
```

GitHub Actions run: [#60](https://github.com/zwb124/hp1020-driver-mac-arm64/actions/runs/52444044514)

## 0.3.7 and earlier

See the commit history and GitHub Actions artifacts for earlier development builds. Versions before 0.3.8 should be treated as development/test builds unless separately marked otherwise.
