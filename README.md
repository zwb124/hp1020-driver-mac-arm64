# HP LaserJet 1020 / 1020 Plus — macOS ARM64 Printer Application

Native Apple Silicon printing for HP LaserJet 1020 / 1020 Plus over a configurable RAW TCP/AppSocket print server or direct USB.

## Project status

- **Stable fallback:** Printer Application 0.3.8 has been physically tested on an Apple Silicon Mac with an HP LaserJet 1020 Plus connected through a UGREEN CM428.
- **Current development build:** 0.4.2 changes the setup flow to a web-free, local IPP Everywhere service. It is not yet a replacement for the hardware-tested 0.3.8 package.
- 0.4.2 replaces the previous HP1020 project installations using the canonical application path, launchd label and local IPP port 8631. Its preinstall cleanup removes previous PAPPL and legacy CUPS project components.

## 0.4.2 design

- PAPPL 1.4.10 provides the local IPP Everywhere endpoint.
- The embedded web interface and custom `/addprinter` setup page are disabled.
- The service listens on `127.0.0.1:8631`; it is intended for printing from this Mac, not sharing the queue to the LAN.
- The network target defaults to the previously tested CM428 RAW TCP address, port 9100. It can be changed with the bundled command-line helper.
- If network configuration is removed, the app searches for a directly attached HP LaserJet 1020 USB printer.
- The Rust engine continues to handle monochrome raster conversion, JBIG1, ZjStream framing and HP ACL firmware transfer.
- The installer removes legacy HP1020 PPD/filter/backend files and queues as part of the requested clean replacement.

## Add the printer in macOS

After installing 0.4.2:

1. Open **System Settings → Printers & Scanners → Add Printer**.
2. Select the **IP** tab.
3. Address: `127.0.0.1:8631`
4. Protocol: **IPP**
5. Queue: `ipp/print`
6. Use the driverless / AirPrint option offered by macOS.

No browser-based setup page is required. The IPP service is local to this Mac.

To change the physical network printer target:

```sh
sudo /Library/Printers/HP1020Printer/bin/configure-network-printer HOST [PORT]
```

Default port is `9100`. To switch to direct USB discovery:

```sh
sudo /Library/Printers/HP1020Printer/bin/configure-network-printer usb
```

Connect the USB printer before restarting the service. The network configuration takes priority whenever `network-host.conf` exists.

## Architecture

```text
macOS System Settings / print dialog
          |
          | IPP Everywhere (127.0.0.1:8631)
          v
HP1020 Printer Application (PAPPL, ARM64)
          |
          | PWG Raster / Apple Raster
          v
Rust HP 1020 engine
  - monochrome raster conversion
  - JBIG1 encoding
  - ZjStream framing
  - ACL firmware transfer
          |
          +---- RAW TCP / AppSocket :9100 ---- CM428 ---- HP 1020
          |
          +---- USB device access ----------------------- HP 1020
```

## Build and compatibility

The installer is built on a native Apple Silicon macOS GitHub Actions runner. End users do not need Xcode, Homebrew, Rust or PAPPL installed. The development package is not Developer ID signed/notarized; macOS may require explicit approval before installation.

Tested host platform: macOS 27.3.1 (build 26C91), Apple Silicon, CUPS 2.3.4. Future macOS compatibility still requires physical verification.

## Diagnostics

```sh
sudo launchctl print system/com.zwb124.hp1020-printer-app
nc -vz 127.0.0.1 8632
```

Application log: `/var/log/hp1020-printer-app-0.4.2.log`.

## Rollback

Do not remove the known-working 0.3.8 installation or legacy queue while testing 0.4.2. The 0.4.2 service is installed side-by-side and does not overwrite the 0.3.8 application, its launchd service, its support files, its IPP port, or legacy CUPS files. See [the Chinese install guide](docs/INSTALL-zh-CN.md) and [troubleshooting guide](docs/TROUBLESHOOTING-zh-CN.md).

Independent community project; not affiliated with HP Inc.
