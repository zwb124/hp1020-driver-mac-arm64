# Changelog

## 0.4.8 — 2027-01-01

- During upgrades, remove the obsolete HP1020 CUPS queue, PPD, filter, backend, and project-specific driver directory before installing the PAPPL-only application. Keep the current PAPPL queue and user configuration/state intact.
- Ensure a normal 0.4.7-to-0.4.8 upgrade cannot leave the old driver registered as a second product path.

## 0.4.7 — 2027-01-01

- Make the PAPPL Printer Application the only supported product architecture.
- Remove the legacy CUPS PPD, raster filter, network backend, their Rust command-line programs, and old packaging scripts.
- Remove the duplicate legacy CUPS build workflow; the repository now builds and tests only the PAPPL application.
- Remove the old Rust CUPS raster parser, which was only used by the deleted `rastertozjs` filter. Keep the shared JBIG1, ZjStream, firmware and FFI engine used by PAPPL.
- Fix Utility reconfiguration so an already-loaded LaunchDaemon is cleanly stopped before it is bootstrapped again.
- Simplify upgrade preinstall handling; remove the old first-install migration path.
- Ensure the complete uninstaller removes the current `HP1020_Printer` queue and known obsolete CUPS driver files. The preserve-state option retains only the current PAPPL configuration/state.
- Make the main-branch workflow the single package build path, prevent active builds from being cancelled, generate SHA-256, and publish the versioned GitHub Release automatically.
- Update documentation and version metadata to 0.4.7.

Hardware validation: the unchanged 0.4.5 print engine has a user-confirmed two-page consecutive-print baseline. The 0.4.7 installer and full install/upgrade/uninstall lifecycle still require target-Mac verification.

## 0.4.6 — 2027-01-01

- Add a custom macOS app icon to HP1020 Printer Utility.
- Bundle the generated AppIcon.icns in the Utility app and installer package.
- Display the Utility version from CFBundleShortVersionString.
- Align app, crate, installer, CI artifact and documentation version metadata.

## 0.4.5 — 2027-01-01

- Load Apple ACL firmware on the first network print after service startup, then reuse initialized state.
- Serialize firmware download and complete RAW TCP print streams.
- Add privileged local control socket and Utility action for firmware reinitialization.
- Clear cached initialization after restart, target changes, initialization failures, or partial stream failures.

Hardware validation: user confirmed two consecutive test pages printed successfully.

## 0.4.4 — 2026-12-31

- Add native SwiftUI setup Utility and configurable RAW TCP target.
- Keep the physical printer address out of the installer and initial configuration.
- Add stable local IPP Everywhere queue and administrator-authorized configuration helper.
- Add complete-removal and preserve-user-state uninstall modes.

## 0.3.8 and earlier

Historical development milestones. These versions are not separate supported product architectures.
