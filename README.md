# HP LaserJet 1020 / 1020 Plus — macOS ARM64 Printer Application

Native Apple Silicon printing for HP LaserJet 1020 / 1020 Plus printers connected through a network print server exposing a RAW TCP socket (tested with UGREEN CM428 on port 9100).

<details>
<summary>Project status</summary>

**Stable release: Printer Application 0.3.8 (ARM64).** On 2026-12-29, the user confirmed that the 0.3.8 package installed on an Apple Silicon Mac and physically printed successfully through the CM428 to an HP LaserJet 1020 Plus.

The legacy CUPS PPD/filter/backend package is retained as a separate fallback. The Printer Application does not overwrite its filter/backend files or remove its queue. Keep the legacy queue until you have independently confirmed the new queue is reliable in your own day-to-day use.

</details>

## Current release

- Package: `HP1020-Printer-Application-0.3.8-arm64.pkg`
- Architecture: Apple Silicon / arm64
- PAPPL: 1.4.10
- Local IPP endpoint: `ipp://127.0.0.1:8631/ipp/print`
- Suggested CUPS queue name: `HP1020_Printer_Application`
- Network printer transport: RAW TCP, default port 9100
- Printer: HP LaserJet 1020 / 1020 Plus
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

The application provides the IPP Printer Application service. PAPPL handles IPP, printer capabilities and job lifecycle; the Rust engine handles the HP-specific raster/JBIG/ZjStream path and Apple ACL firmware transfer.

## Install and configure

See the Chinese step-by-step guide: [docs/INSTALL-zh-CN.md](docs/INSTALL-zh-CN.md).

In brief:

1. Install `HP1020-Printer-Application-0.3.8-arm64.pkg`.
2. Confirm the service is running:
   ```sh
   sudo launchctl print system/com.zwb124.hp1020-printer-app
   ```
3. Add the local IPP printer if the installer has not already added it:
   ```sh
   sudo lpadmin -p HP1020_Printer_Application -E \
     -v ipp://127.0.0.1:8631/ipp/print -m everywhere
   ```
4. Confirm the queue and submit a PDF test page.

## Diagnostics

```sh
sudo launchctl print system/com.zwb124.hp1020-printer-app
lpstat -t
lpstat -v
```

See [docs/TROUBLESHOOTING-zh-CN.md](docs/TROUBLESHOOTING-zh-CN.md) for service, queue, connection and recovery checks.

## Legacy CUPS driver and rollback

The legacy package remains available on the `main` branch. It installs a traditional PPD, raster filter and RAW TCP backend. Its queue is typically named `HP_LaserJet_1020`.

**Do not remove the legacy package or queue just because the Printer Application is installed.** The two implementations are separate. Keep the known-working legacy queue as a fallback until the new application has passed repeated jobs, printer power-cycle tests and normal daily use.

Legacy source and instructions: [main branch](https://github.com/zwb124/hp1020-driver-mac-arm64/tree/main).

## Firmware

The HP LaserJet 1020 family requires its device firmware to be loaded after power-on. The project uses Apple's HP 1020 ACL firmware when available; it does not substitute the HPLIP `.fw` file. Firmware is HP/Apple property and is not redistributed in this repository. The tested CM428 transport sends firmware and print data in separate RAW TCP sessions.

## Build and CI

The ARM64 package is built by the repository's GitHub Actions workflow on an Apple Silicon macOS runner. End users do not need to install Xcode, Homebrew, Rust or PAPPL to install the released package.

## Release history

See [CHANGELOG.md](CHANGELOG.md).

Independent community project; not affiliated with HP Inc.
