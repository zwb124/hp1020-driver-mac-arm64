# HP LaserJet 1020 / 1020 Plus — macOS ARM64 Printer Application

A native Apple Silicon IPP Printer Application for HP LaserJet 1020 / 1020 Plus over a configurable RAW TCP print server such as the UGREEN CM428.

## Release status

- Hardware-validated foundation: version 0.3.8 physically printed on an Apple Silicon Mac through a UGREEN CM428 to an HP LaserJet 1020 Plus.
- Current development target: 0.4.3 introduces a native macOS setup utility and a device address that is independent of the installer.
- 0.4.3 is an engineering build until it passes CI and physical printer tests. Version 0.3.8 remains the last physically validated release.

## 0.4.3 setup model

The installer contains no printer IP address and creates no printer queue.

1. Install HP1020-Printer-Application-0.4.3-arm64.pkg.
2. Open Applications → HP1020 Printer Utility.
3. Enter the CM428 IPv4 address and RAW TCP port (normally 9100).
4. Click Test Connection.
5. Click Save and Add to macOS, then approve the macOS administrator prompt.
6. The utility writes the device target, restarts the local Printer Application, and creates or updates the driverless IPP queue.
7. Print using HP LaserJet 1020 Plus in System Settings or any macOS print dialog.

The system queue points to the stable local URI ipp://127.0.0.1:8631/ipp/print. The Printer Application uses the current target from its protected configuration file for each print job. Changing the CM428 address therefore does not change the macOS queue URI and does not require reinstalling the package.

## Changing the printer address

Open HP1020 Printer Utility, enter the new address, test it, and save. The utility requests administrator authorization, atomically updates the configuration, restarts the service, and ensures the macOS queue points to the local IPP endpoint.

The package never writes a sample or default CM428 IP into the installed configuration. A fresh install starts without a network printer queue until the user configures one.

## Architecture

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
    RAW TCP / AppSocket to configured CM428 address:9100
           |
    HP LaserJet 1020 / 1020 Plus

The printer device URI inside PAPPL is stable (hp1020://primary). The physical host and port are read from the root-owned configuration for each job. The setup utility uses a local administrator authorization prompt; it does not expose a network configuration web page.

## Build and compatibility

The ARM64 package is built on a native Apple Silicon macOS GitHub Actions runner. End users do not need Xcode, Homebrew, Rust, PAPPL, or a compiler installed.

The engineering package is ad-hoc signed, not Developer ID signed/notarized. macOS may require explicit user approval. Future macOS compatibility requires testing on each target release; legacy PPD/filter support is not assumed.

## Diagnostics

    sudo launchctl print system/com.zwb124.hp1020-printer-app
    lpstat -t
    nc -vz 127.0.0.1 8631

Service log: /var/log/hp1020-printer-app.log.

## Rollback

0.4.3 is not a replacement for the hardware-tested 0.3.8 until the new installer and address-change flow pass physical testing. Keep the prior installer available during evaluation.

Independent community project; not affiliated with HP Inc.
