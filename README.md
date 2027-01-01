# HP LaserJet 1020 / 1020 Plus — macOS ARM64 Printer Application

Native Apple Silicon IPP Everywhere Printer Application for HP LaserJet 1020 / 1020 Plus, using a configurable RAW TCP print server such as the UGREEN CM428.

## Release status

- **Current release: 0.4.8.**
- **Hardware baseline:** version 0.4.5 printed two consecutive test pages successfully on an Apple Silicon Mac through a UGREEN CM428 to an HP LaserJet 1020 Plus.
- Version 0.4.8 removes the obsolete CUPS driver implementation and build path, consolidates the project on PAPPL, fixes service restart handling, and updates installer lifecycle and release automation, including automatic removal of obsolete CUPS files during upgrades.
- The 0.4.8 package must still be installed and checked on the target Mac; CI validation is not a substitute for physical paper-output confirmation.
- The installer and Utility are ad-hoc signed, not Developer ID signed or notarized. macOS may require manual approval.

## Download and installation

Download the current package from [GitHub Releases](https://github.com/zwb124/hp1020-driver-mac-arm64/releases).

1. Install the package on an Apple Silicon Mac.
2. Open **Applications → HP1020 Printer Utility**.
3. Enter the RAW TCP print-server IPv4 address and port (normally `9100`).
4. Click **测试连接**.
5. Click **保存并添加到 macOS**, then approve the administrator prompt.
6. Open **System Settings → Printers & Scanners** and print using **HP LaserJet 1020 Plus**.

The installer does not contain a printer IP address and does not create a preconfigured physical-printer queue. Configure the target after installation.

## Architecture

The macOS print queue uses the stable local URI:

```
ipp://127.0.0.1:8631/ipp/print
```

The PAPPL Printer Application uses the stable device URI `hp1020://primary`. The current physical host and port are read from a root-owned configuration file for each job.

```
HP1020 Printer Utility (SwiftUI)
       | administrator-authorized local helper
       v
root-owned network config + launchd restart
       |
macOS driverless IPP Everywhere queue (localhost:8631)
       |
PAPPL 1.4.10 Printer Application
       |
Rust JBIG1 / ZjStream engine + ACL firmware transfer
       |
RAW TCP / AppSocket print server
       |
HP LaserJet 1020 / 1020 Plus
```

Firmware initialization and complete print streams are serialized. The first network job after service startup loads the ACL firmware and waits for printer initialization; later jobs reuse the in-memory initialized state. After a printer power cycle or controller reset, use **重新初始化打印机** in the Utility. Restarting the service also clears the in-memory state so the next job initializes the printer again.

## Changing the printer address

Open **HP1020 Printer Utility**, enter the new address and port, test the connection, and save. The utility invokes a fixed privileged helper, which atomically updates the protected configuration, restarts the service, and ensures the macOS queue points to the local IPP endpoint. No reinstall or queue recreation is required.

## Uninstall

Run:

```
/Library/Printers/HP1020Printer/uninstall.command
```

Choose either:
1. **Complete uninstall:** remove the Utility, Printer Application, LaunchDaemon, macOS print queue, network configuration, runtime state, and obsolete HP1020 CUPS driver files.
2. **Uninstall but preserve configuration/state:** remove the application and service while retaining the current network target and PAPPL state.

The project no longer provides, builds, installs, or supports the old PPD/filter/backend CUPS driver. The uninstaller removes its known system files if they remain from an earlier installation.

## Diagnostics

```bash
sudo launchctl print system/com.zwb124.hp1020-printer-app
lpstat -t
nc -vz 127.0.0.1 8631
tail -n 200 /var/log/hp1020-printer-app.log
```

## Build and compatibility

Builds run on a native Apple Silicon macOS GitHub Actions runner. End users do not need Xcode, Homebrew, Rust, PAPPL, or a compiler.

The application targets macOS 13 or later and Apple Silicon. Future macOS releases require validation on those systems. The ACL firmware is a separate third-party component; see `NOTICE` and the installed `FIRMWARE-NOTICE.txt` for its source and rights notice.

Independent community project; not affiliated with HP Inc.
