# HP LaserJet 1020 / 1020 Plus — macOS ARM64 Network Driver

Native Apple Silicon print support for an HP LaserJet 1020/1020 Plus connected through a network print server exposing a raw TCP print socket.

**Current status:** the legacy CUPS PPD/filter/backend package has passed a physical print test on an Apple Silicon Mac with the CM428 at TCP port 9100 (2026-12-28). A separate Printer Application migration is in progress on the `printer-application` branch; the tested legacy package remains the fallback until the replacement passes the same hardware test.

## Current legacy package

- Native Rust raster/JBIG/ZjStream pipeline; no Intel binary and no Rosetta 2.
- Raw TCP backend for print servers, default port 9100.
- Apple `hp1020.acl` firmware wrapper matching the ACL branch of foo2zjs `arm2hpdl`.
- PPD for 1020 / 1020 Plus, 600 dpi, A4/Letter/Legal and toner controls.
- Installer package, queue configuration helper and uninstaller.
- GitHub Actions build targeting aarch64-apple-darwin.

The raster, JBIG1 and ZjStream implementation is adapted from UtkarshChandel/hp1020-macos-driver and licensed GPL-2.0-or-later. See NOTICE.

### Hardware validation

On 2026-12-28, the package was installed on an Apple Silicon Mac and configured for a CM428 print server at `10.164.16.91:9100`. Both installed executables reported `arm64`, the Apple ACL firmware was present, CUPS accepted the job, and the HP LaserJet 1020 Plus physically printed the test page.

This is a successful initial end-to-end test, not yet broad validation across macOS releases, sleep/wake cycles, printer power cycles, media sizes, or repeated jobs.

### Firmware

The HP LaserJet 1020 requires firmware after power-on. The legacy backend uses Apple's `hp1020.acl` firmware (header `20050309`), not the HPLIP `.fw` file.

During package installation, a postinstall script copies the ACL from the existing Apple/HP driver bundle:

`/Library/Printers/hp/laserjet/hplaserjetzjs.bundle/Contents/Resources/hp1020.acl`

into the new driver's private location:

`/Library/Printers/hp1020/firmware/hp1020.acl`

The firmware is not bundled or redistributed by this project. The backend sends it as a separate RAW TCP session, closes it, waits five seconds, then sends the ZjStream job in a new session. The CM428 path has now passed one physical print test with this sequence.

## Printer Application migration

The `printer-application` branch is a parallel migration to a PAPPL-based IPP Everywhere Printer Application. It is intentionally separate from the tested legacy package.

The target architecture is:

1. macOS submits a driverless IPP job to the local Printer Application.
2. PAPPL advertises an IPP Everywhere printer and accepts standard raster jobs.
3. A PAPPL raster callback passes monochrome page data and print options to the existing Rust ZjStream/JBIG engine.
4. The application opens the CM428 RAW TCP connection, transfers the Apple ACL firmware when needed, waits for printer initialization, and sends the ZjStream job.
5. The macOS queue is configured with the driverless `everywhere` model; no project PPD, CUPS filter registration, or custom CUPS backend is installed.

PAPPL is the planned framework because it provides the IPP service, printer capabilities, job lifecycle, and network-device abstractions. The migration must first prove compatibility with the macOS build environment and the exact raster callback/data format before replacing any working component. The legacy branch/package remains available as a rollback.

See [docs/PRINTER-APPLICATION-PLAN.md](docs/PRINTER-APPLICATION-PLAN.md) for design decisions and validation gates.

## Build the legacy package

On an Apple Silicon Mac with Xcode Command Line Tools and Rust:

```sh
rustup target add aarch64-apple-darwin
packaging/build-pkg.sh
```

The installer is written to `dist/HP-LaserJet-1020-ARM64-0.2.0.pkg`.

## Install and configure the legacy package

1. Make sure the legacy HP LaserJet 1020 driver is installed so the Apple ACL firmware can be copied.
2. Install the generated package.
3. Configure the print-server address (RAW port 9100):

```sh
sudo /Library/Printers/hp1020/configure-printer.sh 10.164.16.91 9100
```

## Verify architecture

```sh
file /usr/libexec/cups/filter/rastertozjs
file /usr/libexec/cups/backend/hp1020net
```

Both executables must report arm64 only.

## Uninstall the legacy package

```sh
sudo /Library/Printers/hp1020/uninstall.sh
```

Independent community project; not affiliated with HP Inc. Printer firmware remains HP's property and is not redistributed here.
