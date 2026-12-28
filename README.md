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

## Firmware requirement

The HP LaserJet 1020 requires firmware after power-on. This project uses the Apple `hp1020.acl` file (expected header `20050309`) already installed by Apple's legacy HP driver. It wraps that file with the HP ACL download header and PJL language selector; it does not use the unrelated HPLIP `hp_laserjet_1020.fw` file.

The backend sends the firmware as a separate RAW TCP session, closes that session, waits five seconds (the interval documented by foo2zjs), then sends the ZjStream print job in a new session. This is consistent with the established firmware-download workflow, but some USB print servers may not correctly forward firmware downloads. Do not treat a successful TCP connection or successful build as proof of printer compatibility.

Default firmware path:

    /Library/Printers/hp/laserjet/hplaserjetzjs.bundle/Contents/Resources/hp1020.acl

If the file is elsewhere, set `HP1020_ACL_PATH` in the backend environment. `HP1020_SKIP_FIRMWARE=1` skips firmware transfer only if the firmware is already loaded since the printer's last power-on.

## Build

On an Apple Silicon Mac with Xcode Command Line Tools and Rust:

    rustup target add aarch64-apple-darwin
    packaging/build-pkg.sh

The installer is written to `dist/HP-LaserJet-1020-ARM64-0.2.0.pkg`.

## Install and configure

1. Install the generated package.
2. Confirm that the Apple firmware file exists at the default path above. If not, copy the original `hp1020.acl` from the legacy HP driver bundle into that location.
3. Configure the print-server address (the default RAW port is 9100):

    sudo /Library/Printers/hp1020/configure-printer.sh 10.164.16.91 9100

The example address above is the CM428 address used during development; replace it if your print server changes.

## Verify architecture

After installation:

    file /usr/libexec/cups/filter/rastertozjs
    file /usr/libexec/cups/backend/hp1020net
    lipo -archs /usr/libexec/cups/filter/rastertozjs
    lipo -archs /usr/libexec/cups/backend/hp1020net

Both executables must report arm64 only.

## Uninstall

    sudo /Library/Printers/hp1020/uninstall.sh

Independent community project; not affiliated with HP Inc. Printer firmware remains HP's property and is not redistributed here.
