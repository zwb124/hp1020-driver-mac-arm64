# HP LaserJet 1020 / 1020 Plus — macOS ARM64 Network Driver

Native Apple Silicon CUPS driver for an HP LaserJet 1020/1020 Plus attached to a network print server exposing a raw TCP print socket.

**Important:** the raster/JBIG/ZjStream pipeline is adapted from a native Rust driver. The TCP backend and firmware initialization path are experimental until validated with the exact USB print-server model and firmware. A successful build does not prove that the adapter forwards firmware uploads correctly.

## Included

- Native Rust CUPS raster filter; no Intel binary and no Rosetta 2.
- Configurable raw TCP backend; default port 9100.
- PPD for 1020 / 1020 Plus, 600 dpi, A4/Letter/Legal and toner controls.
- Firmware downloader with SHA-256 verification.
- Installer package build script, queue configuration helper and uninstaller.
- GitHub Actions build targeting aarch64-apple-darwin.

The raster, JBIG1 and ZjStream implementation is adapted from UtkarshChandel/hp1020-macos-driver and licensed GPL-2.0-or-later. See NOTICE.

## Build

Build on an Apple Silicon Mac with Xcode Command Line Tools and Rust installed:

    rustup target add aarch64-apple-darwin
    packaging/build-pkg.sh

The installer is written to dist/HP-LaserJet-1020-ARM64-0.1.0.pkg.

## Install and configure

1. Install the generated package.
2. Download the HP firmware:

    sudo /Library/Printers/hp1020/fetch-firmware.sh

3. Configure the print-server IP and port (9100 is only a default example):

    sudo /Library/Printers/hp1020/configure-printer.sh 192.168.1.50 9100

Replace the example address with the actual print-server address.

## Firmware and adapter compatibility

The LaserJet 1020 family requires firmware after power-on. The backend currently opens a TCP session, sends the verified HPLIP firmware image, closes that session, waits 35 seconds, then opens a second session for the ZjStream job.

This is not confirmed for every USB print server. Some adapters accept only normal print jobs, reject firmware transfers, or expose LPR/IPP rather than raw TCP. If the adapter rejects firmware upload, printing will fail until its protocol is characterized. Do not skip firmware unless it has already been loaded since the printer's last power cycle.

Advanced environment settings:
- HP1020_FIRMWARE_PATH: override the firmware path.
- HP1020_SKIP_FIRMWARE=1: skip firmware transfer only when firmware is already resident.

## Verify architecture

After installation, run:

    file /usr/libexec/cups/filter/rastertozjs
    file /usr/libexec/cups/backend/hp1020net
    lipo -archs /usr/libexec/cups/filter/rastertozjs
    lipo -archs /usr/libexec/cups/backend/hp1020net

Both executables must report arm64 only.

## Uninstall

    sudo /Library/Printers/hp1020/uninstall.sh

Independent community project; not affiliated with HP Inc. Printer firmware remains HP's property and is downloaded from the HPLIP plugin rather than redistributed here.
