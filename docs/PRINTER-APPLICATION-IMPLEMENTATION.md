# Printer Application implementation status

## Existing validated foundation

- PAPPL 1.4.10 is pinned and built in an Apple Silicon CI job.
- The Rust library exposes a C ABI for page conversion, ZjStream finalization, and the separate Apple ACL / print-data TCP sessions.
- The PAPPL C adapter accepts 1-bit monochrome raster pages, converts each page through the existing Rust encoder, and sends the completed job to a configurable RAW TCP endpoint.
- Version 0.3.8 was physically tested by the user through a UGREEN CM428 to an HP LaserJet 1020 Plus.

## 0.4.3 — native configuration and stable device identity

- The package contains no network-host.conf, sample IP, or preconfigured queue.
- HP1020 Printer Utility.app tests the configured IPv4/RAW TCP endpoint with Network.framework.
- On save, the app invokes a fixed root-owned helper through the standard macOS administrator authorization dialog. Host and port are passed as separate AppleScript arguments and validated again by the helper.
- The helper atomically writes the root-owned configuration, restarts the launchd Printer Application, and creates or updates the driverless CUPS queue at ipp://127.0.0.1:8631/ipp/print.
- PAPPL uses the stable device URI hp1020://primary. The print callback resolves the current host and port from the protected config file for each job. This makes an address change independent of the macOS queue URI.
- A configuration marker distinguishes a user-configured installation during later upgrades so the package can preserve the target and queue. The one-time migration from the earlier 0.4.2 package removes its build-time default address and old queue.
- The service remains local-only; the configuration helper is not exposed over the network.

## Validation still required

- Native SwiftUI compilation on the CI macOS runner.
- Package payload audit proving there is no baked-in IP or network-host.conf.
- First-run service startup with no configured network queue.
- Administrator authorization and configuration helper execution.
- Queue creation using IPP Everywhere.
- Address-change test proving the macOS queue URI stays stable while jobs use the new target.
- Reboot persistence and physical CM428 printing.
- Do not mark 0.4.3 hardware validated until the user confirms paper output.
