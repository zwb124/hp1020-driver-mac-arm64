# HP LaserJet 1020 / 1020 Plus — macOS ARM64 Network Driver

Native Apple Silicon CUPS driver for an HP LaserJet 1020/1020 Plus attached to a network print server exposing a raw TCP print socket.

**Status: experimental.** The ARM64 raster/JBIG/ZjStream pipeline and Apple ACL firmware framing are implemented, but the exact CM428 USB print-server path has not yet been validated by a physical print test.

## Included

- Native Rust CUPS raster filter; no Intel binary and no Rosetta 2.
- Raw TCP backend for print servers, default port 9100.
- Apple `hp1020.acl` firmware wrapper matching the ACL branch of foo2zjs `arm2hpdl`.
- PPD for 1020 / 1020 Plus, 600 dpi, A4/Letter/Legal and toner controls.
- Installer package, queue configuration helper and uninstaller.
- GitHub Actions build targeting aarch64-apple-darwin.

The raster, JBIG1 and ZjStream implementation is adapted from UtkarshChandel/hp1020-macos-driver and licensed GPL-2.0-or-later. See NOTICE.

## Firmware

The HP LaserJet 1020 requires firmware after power-on. The driver uses Apple's legacy `hp1020.acl` firmware (header `20050309`), not the HPLIP `.fw` file.

During package installation, a postinstall script copies the ACL from the existing Apple/HP driver bundle:

`/Library/Printers/hp/laserjet/hplaserjetzjs.bundle/Contents/Resources/hp1020.acl`

into the new driver's private location:

`/Library/Printers/hp1020/firmware/hp1020.acl`

If the old driver is not installed, install it first and rerun this package installer. The firmware is not bundled or redistributed by this project.

For troubleshooting, the backend accepts `HP1020_ACL_PATH` to override the firmware path. `HP1020_SKIP_FIRMWARE=1` skips transfer only when firmware has already been loaded since the printer's last power-on.

The backend sends the firmware as a separate RAW TCP session, closes it, waits five seconds, then sends the ZjStream job in a new session. This follows the established foo2zjs firmware-download sequence, but some USB print servers may not correctly forward the firmware stream. A successful build or TCP connection does not prove compatibility.

## Build

On an Apple Silicon Mac with Xcode Command Line Tools and Rust:

```sh
rustup target add aarch64-apple-darwin
packaging/build-pkg.sh
```

The installer is written to `dist/HP-LaserJet-1020-ARM64-0.2.0.pkg`.

## Install and configure

1. Make sure the legacy HP LaserJet 1020 driver is installed so the Apple ACL firmware can be copied.
2. Install the generated package.
3. Configure the print-server address (RAW port 9100):

```sh
sudo /Library/Printers/hp1020/configure-printer.sh 10.164.16.91 9100
```

Replace the example address if your print server changes.

## Verify architecture

```sh
file /usr/libexec/cups/filter/rastertozjs
file /usr/libexec/cups/backend/hp1020net
lipo -archs /usr/libexec/cups/filter/rastertozjs
lipo -archs /usr/libexec/cups/backend/hp1020net
```

Both executables must report arm64 only.

## Uninstall

```sh
sudo /Library/Printers/hp1020/uninstall.sh
```

Independent community project; not affiliated with HP Inc. Printer firmware remains HP's property and is not redistributed here.
