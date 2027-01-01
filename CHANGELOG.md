# Changelog

## 0.4.6 — 2027-01-01

- Add a custom macOS app icon to HP1020 Printer Utility, featuring the HP LaserJet 1020 printer and a settings gear.
- Bundle the generated AppIcon.icns in the Utility app and installer package.
- Display the Utility version in the app window, sourced directly from CFBundleShortVersionString.
- Align the app bundle, Rust crate, installer, legacy package script, CI artifact and documentation version metadata at 0.4.6.

Installer: `HP1020-Printer-Application-0.4.6-arm64.pkg`

Signing: ad-hoc signed; not Developer ID signed or notarized.

## 0.4.5 — 2027-01-01

- Load Apple ACL firmware automatically on the first network print after the Printer Application starts, then reuse the initialized state for subsequent jobs.
- Serialize firmware initialization and complete RAW TCP print streams so consecutive or overlapping PAPPL jobs cannot interleave transport data.
- Add a privileged local control socket and a Utility action to force firmware reinitialization after printer power cycling or a printer-side reset.
- Clear cached initialization after service restart, target changes, initialization failures, or partial print-stream failures.
- Keep the five-second firmware loading delay only for actual initialization; ordinary subsequent jobs no longer incur it.
- Add CI checks for the local control socket and package the reinitialization helper.

Installer: `HP1020-Printer-Application-0.4.5-arm64.pkg`

Signing: ad-hoc signed; not Developer ID signed or notarized.

## 0.4.4 — 2026-12-31

First hardware-validated release of the native, web-free Printer Application setup flow.

- Add the native SwiftUI macOS utility for configuring a CM428 (or another RAW TCP print server) IPv4 address and port.
- Keep the physical printer address out of the binary, installer, launchd plist, and initial configuration.
- Use the stable PAPPL device URI `hp1020://primary` and resolve the current protected host/port for each print job.
- Add an administrator-authorized helper that atomically saves the target, restarts the service, and creates or updates the local IPP Everywhere queue.
- Keep the macOS queue URI stable at `ipp://127.0.0.1:8631/ipp/print` when the physical printer-server address changes.
- Fix LaunchDaemon registration by explicitly enabling the system service before bootstrap.
- Prepare the state directory and service log during installation.
- Add a launchable uninstaller with complete-removal and preserve-user-state choices.
- Add CI validation that installs the built package and checks actual system LaunchDaemon registration and local IPP service startup.
- Hardware validation: user confirmed successful physical printing on an Apple Silicon Mac through a UGREEN CM428 to an HP LaserJet 1020 Plus (2026-12-31).

Installer: `HP1020-Printer-Application-0.4.4-arm64.pkg`

Signing: ad-hoc signed; not Developer ID signed or notarized.

## 0.3.8 — 2026-12-29

- Built against PAPPL 1.4.10 on an Apple Silicon macOS runner.
- Hardware-validated print-engine foundation: user confirmed physical printing through a UGREEN CM428 to an HP LaserJet 1020 Plus.
- The legacy CUPS PPD/filter/backend driver remains a separate fallback and is not removed by installing the Printer Application.

Installer: `HP1020-Printer-Application-0.3.8-arm64.pkg`

SHA-256:

    9fea6bb400ed6be8c9d93ae138b9d870262b39f3cfaf8d858693b3ac8249be70

GitHub Actions run: https://github.com/zwb124/hp1020-driver-mac-arm64/actions/runs/52444044514

## 0.3.7 and earlier

See the commit history and GitHub Actions artifacts for earlier development builds. Versions before 0.3.8 should be treated as development/test builds unless separately marked otherwise.
