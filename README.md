# HP LaserJet 1020 / 1020 Plus — macOS ARM64 Printer Application

A native Apple Silicon IPP Printer Application for HP LaserJet 1020 / 1020 Plus over a configurable RAW TCP print server such as the UGREEN CM428.

## Release status

- **Current release: 0.4.4 (2026-12-31).**
- **Hardware validation completed:** the user confirmed successful physical printing on an Apple Silicon Mac through a UGREEN CM428 to an HP LaserJet 1020 Plus after configuring the correct printer-server address.
- The 0.4.4 release includes the native setup utility, stable local IPP queue, protected configurable network target, launchd registration fix, and bundled uninstall command.
- The installer is ad-hoc signed and is not Developer ID signed/notarized. macOS may require the user to approve opening the utility or installer.

## Download and installation

Download `HP1020-Printer-Application-0.4.4-arm64.pkg` from the GitHub Releases page and open it on an Apple Silicon Mac.

1. Install the package.
2. Open **Applications → HP1020 Printer Utility**.
3. Enter the CM428 (or other RAW TCP print server) IPv4 address and RAW TCP port (normally `9100`).
4. Click **Test Connection**.
5. Click **Save and Add to macOS**, then approve the macOS administrator prompt.
6. Open **System Settings → Printers & Scanners** and print using **HP LaserJet 1020 Plus**.

The installer does not contain a printer IP address and does not create a preconfigured physical-printer queue. Configure the target after installation.

## How it works

The macOS queue points to the stable local URI:

```
ipp://127.0.0.1:8631/ipp/print
```

The Printer Application uses the current target from its protected configuration file for each print job. Changing the CM428 address therefore does not change the macOS queue URI and does not require reinstalling the package.

```
HP1020 Printer Utility (SwiftUI)
       | administrator-authorized local helper
       v
root-owned device config + launchd restart
       |
macOS CUPS queue (IPP Everywhere, localhost:8631)
       |
HP1020 Printer Application (PAPPL 1.4.10)
       |
Rust raster / JBIG1 / ZjStream engine + Apple ACL transfer
       |
RAW TCP / AppSocket to configured print-server address:9100
       |
HP LaserJet 1020 / 1020 Plus
```

The PAPPL device URI is stable (`hp1020://primary`). The physical host and port are read from the root-owned configuration for each job. The setup utility uses a local administrator authorization prompt; it does not expose a network configuration web page.

## Changing the printer address

Open **HP1020 Printer Utility**, enter the new address and port, test the connection, and save. The utility requests administrator authorization, atomically updates the configuration, restarts the service, and ensures the macOS queue points to the local IPP endpoint. No reinstall or queue recreation is required.

## Uninstall

Run:

```
/Library/Printers/HP1020Printer/uninstall.command
```

The uninstaller offers two choices:

1. **Complete uninstall:** remove the application, background service, print queue, network configuration, and runtime state.
2. **Remove the application but preserve configuration/state:** remove the application and service while retaining the user's network target and PAPPL state.

The legacy CUPS PPD/filter fallback is separate; do not remove it unless you intend to uninstall that older driver too.

## Diagnostics

```bash
sudo launchctl print system/com.zwb124.hp1020-printer-app
lpstat -t
nc -vz 127.0.0.1 8631
```

Service log: `/var/log/hp1020-printer-app.log`.

## Build and compatibility

The ARM64 package is built on a native Apple Silicon macOS GitHub Actions runner. End users do not need Xcode, Homebrew, Rust, PAPPL, or a compiler installed.

The current package is ad-hoc signed, not Developer ID signed/notarized. Future macOS compatibility requires testing on each target release; legacy PPD/filter support is not assumed.

Independent community project; not affiliated with HP Inc.
