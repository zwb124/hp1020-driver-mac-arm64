# HP LaserJet 1020 / 1020 Plus — macOS ARM64 Printer Application

Native Apple Silicon printing for HP LaserJet 1020 / 1020 Plus printers connected through a network print server exposing a RAW TCP socket (tested with UGREEN CM428 on port 9100).

## Project status

**Stable release: Printer Application 0.3.8 (ARM64).** On 2026-12-29, the user confirmed that the 0.3.8 package installed on an Apple Silicon Mac and physically printed successfully through the CM428 to an HP LaserJet 1020 Plus.

The legacy CUPS PPD/filter/backend package is retained as a separate fallback. The Printer Application does not overwrite its filter/backend files or remove its queue. Keep the legacy queue until you have independently confirmed the new queue is reliable in day-to-day use.

## Current release

- Package: `HP1020-Printer-Application-0.3.8-arm64.pkg`
- Architecture: Apple Silicon / arm64
- PAPPL: 1.4.10
- Local IPP endpoint: `ipp://127.0.0.1:8631/ipp/print`
- Automatically created CUPS queue: `HP1020_Printer_Application`
- Network printer transport: RAW TCP, default port 9100
- Default target baked into this CI package: `10.164.16.91:9100`
- Tested host: macOS 27.3.1 (build 26C91), CUPS 2.3.4, Apple Silicon
- Installer package is not Developer ID signed/notarized. macOS may require opening it via Finder's contextual menu or approving it in Privacy & Security.

## Architecture

```text
macOS print dialog / lp
        |
        | IPP Everywhere (localhost:8631)
        v
HP1020 Printer Application (PAPPL, ARM64)
        |
        | PWG Raster / Apple Raster
        v
Rust HP 1020 engine
  - monochrome raster conversion
  - JBIG1 encoding
  - ZjStream framing
  - Apple ACL firmware transfer
        |
        | TCP RAW / AppSocket :9100
        v
Network print server (tested: UGREEN CM428)
        |
        v
HP LaserJet 1020 / 1020 Plus
```

PAPPL handles IPP, printer capabilities and job lifecycle; the Rust engine handles the HP-specific raster/JBIG/ZjStream path and Apple ACL firmware transfer.

## Install and configure

See the Chinese step-by-step guide: [docs/INSTALL-zh-CN.md](docs/INSTALL-zh-CN.md).

The installer installs the app, bundled runtime libraries and ACL firmware, registers the launchd service, starts it, waits for the local IPP endpoint, and creates the CUPS queue. The default network host/port are embedded in the launchd plist by the build; edit that plist and restart the service to use a different print-server address.

## Diagnostics

```sh
sudo launchctl print system/com.zwb124.hp1020-printer-app
lpstat -t
lpstat -v
```

The application log is `/var/log/hp1020-printer-app.log`; the install-time queue setup log is `/var/log/hp1020-printer-app-install.log`.

See [docs/TROUBLESHOOTING-zh-CN.md](docs/TROUBLESHOOTING-zh-CN.md) for service, queue, connection and recovery checks.

## Legacy CUPS driver and rollback

The legacy package remains available on the `main` branch. It installs a traditional PPD, raster filter and RAW TCP backend. Its queue is typically named `HP_LaserJet_1020`.

**Do not remove the legacy package or queue just because the Printer Application is installed.** The two implementations are separate. Keep the known-working legacy queue as a fallback until the new application has passed repeated jobs, printer power-cycle tests and normal daily use.

Legacy source and instructions: [main branch](https://github.com/zwb124/hp1020-driver-mac-arm64/tree/main).

## Firmware

The installer bundles the HP 1020 ACL firmware as `/Library/Printers/HP1020Printer/firmware/hp1020.acl`. The CI packaging script fetches it from a pinned source revision in `anxkhn/hp1020-driver-mac` and records the source commit in `FIRMWARE-NOTICE.txt`. The firmware is HP's property; see that notice for provenance and rights. The application sends firmware and print data in separate RAW TCP sessions.

## Build and CI

The ARM64 package is built by the repository's GitHub Actions workflow on an Apple Silicon macOS runner. End users do not need to install Xcode, Homebrew, Rust or PAPPL to install the released package.

## Release history

See [CHANGELOG.md](CHANGELOG.md).

Independent community project; not affiliated with HP Inc.
