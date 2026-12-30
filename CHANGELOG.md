# Changelog

## 0.4.3 — planned engineering build

- Add a native SwiftUI macOS setup utility for configuring the CM428 IPv4 address and RAW TCP port.
- Remove the build-time default printer IP and do not ship a preconfigured network target or CUPS queue.
- Use a stable PAPPL device URI (hp1020://primary) and resolve the current protected host/port configuration for every print job.
- Add an administrator-authorized helper that atomically saves the target, restarts the service, and creates/updates the local IPP Everywhere queue.
- Preserve the local IPP queue URI when the physical printer address changes; no package reinstall is required.
- Not yet hardware validated. 0.3.8 remains the last physically validated release.

## 0.3.8 — 2026-12-29

- Bumped the ARM64 Printer Application installer version to 0.3.8.
- Built against PAPPL 1.4.10 on an Apple Silicon macOS runner.
- CI validates the packaged application payload, dynamic library loading, service startup and local IPP smoke test.
- Hardware validation: user confirmed that 0.3.8 physically printed successfully on an Apple Silicon Mac through a UGREEN CM428 to an HP LaserJet 1020 Plus (2026-12-29).
- The legacy CUPS PPD/filter/backend driver remains a separate fallback and must not be removed as part of installing or upgrading the Printer Application.

Installer: HP1020-Printer-Application-0.3.8-arm64.pkg

SHA-256:

    9fea6bb400ed6be8c9d93ae138b9d870262b39f3cfaf8d858693b3ac8249be70

GitHub Actions run: https://github.com/zwb124/hp1020-driver-mac-arm64/actions/runs/52444044514

## 0.3.7 and earlier

See the commit history and GitHub Actions artifacts for earlier development builds. Versions before 0.3.8 should be treated as development/test builds unless separately marked otherwise.
