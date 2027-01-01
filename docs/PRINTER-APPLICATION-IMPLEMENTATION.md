# Printer Application implementation status

## Version 0.4.5 — firmware lifecycle and job serialization

- Firmware is loaded on the first network print after the Printer Application starts, then reused for later jobs in that process.
- A Rust transport mutex serializes firmware download and each complete ZjStream send operation.
- A root-owned local Unix-domain control socket supports immediate firmware reload from the SwiftUI utility.
- Service restart, target change, initialization failure, and partial print-stream failure invalidate cached initialization.
- Use manual reinitialization after printer power cycling or a printer-side controller reset.

## Released version 0.4.4 — hardware validated

- Native SwiftUI setup utility configures the CM428 (or another RAW TCP print server) IPv4 address and port.
- The package contains no `network-host.conf`, sample IP, or preconfigured physical-printer queue.
- On save, the utility invokes a fixed root-owned helper through the standard macOS administrator authorization dialog. Host and port are validated again by the helper.
- The helper atomically writes the protected configuration, enables and restarts the launchd Printer Application, and creates or updates the driverless CUPS queue at `ipp://127.0.0.1:8631/ipp/print`.
- PAPPL uses the stable device URI `hp1020://primary`; each print job resolves the current host and port from the protected configuration file.
- The local IPP listener binds only to loopback. No network-accessible setup web page is enabled.
- Installer includes a launchable uninstaller with complete removal and preserve-user-state modes.
- LaunchDaemon installation explicitly enables the service before bootstrap and prepares the state directory and log file.
- **Physical validation passed:** the user confirmed actual printing on an Apple Silicon Mac through a UGREEN CM428 to an HP LaserJet 1020 Plus on 2026-12-31.

## Release limitations

- Installer and app are ad-hoc signed, not Developer ID signed/notarized. macOS may require explicit user approval.
- Compatibility with future macOS releases must be verified on those releases.
- The legacy CUPS PPD/filter/backend driver remains a separate fallback and is not removed by installing this Printer Application.

## Build and CI validation

The GitHub Actions workflow builds on a native Apple Silicon macOS runner, tests the Rust engine, builds PAPPL and the SwiftUI utility, validates the package payload and dynamic libraries, runs IPP smoke tests, then installs the package and verifies LaunchDaemon registration and the local IPP listener.
