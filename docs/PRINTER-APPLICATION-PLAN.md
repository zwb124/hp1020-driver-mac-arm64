# PAPPL Printer Application — product architecture

## Scope

This repository has one product architecture: the native ARM64 PAPPL Printer Application. The former standalone CUPS PPD/filter/backend implementation, its command-line binaries, build scripts, and migration/fallback documentation are removed. Do not reintroduce a second driver architecture.

## Runtime architecture

```
macOS print dialog
      |
      | IPP Everywhere: 127.0.0.1:8631
      v
PAPPL Printer Application
      |
      | stable device URI: hp1020://primary
      | reads current target from protected config
      v
Rust FFI + ZjStream / JBIG1 engine
      |
      | ACL firmware session, then separate ZjStream session
      v
User-configured RAW TCP print server
      |
      v
HP LaserJet 1020 / 1020 Plus
```

The SwiftUI Utility tests the selected TCP endpoint and invokes a fixed root-owned helper using macOS administrator authorization. The helper atomically writes the target, restarts the LaunchDaemon, and creates or updates the local driverless IPP queue.

## Configuration invariants

1. No physical printer IP is compiled into the executable, package scripts, launchd plist, or initial configuration.
2. A fresh install creates no physical-printer queue; the user configures the target after installation.
3. The macOS queue uses `ipp://127.0.0.1:8631/ipp/print`.
4. The PAPPL device URI remains `hp1020://primary`.
5. The current host and port are read from a root-owned configuration file for each job.
6. Changing the target does not change the local IPP URI or require queue recreation.
7. Upgrades stop the current service before replacing its executable and libraries, while preserving the user's current configuration, PAPPL state, and queue.
8. The helper is local and administrator-authorized; no network configuration web interface is exposed.

## Service lifecycle

- LaunchDaemon: `com.zwb124.hp1020-printer-app`.
- Runtime payload: `/Library/Printers/HP1020Printer`.
- Persistent state/config: `/Library/Application Support/HP1020Printer`.
- Utility helper validates host and port, writes config atomically, boots out the loaded service if present, enables and bootstraps it, then kickstarts it.
- Complete uninstall removes the Utility, payload, service, queue, persistent state and known obsolete CUPS driver files.
- Preserve-state uninstall removes the application/service but keeps the current PAPPL configuration and state.
- No migration or runtime fallback to the former CUPS driver is supported.

## Firmware and transport

The first network print after service startup downloads Apple ACL firmware in a dedicated TCP session, closes that session, waits for the printer to initialize, then opens a new RAW TCP session for the complete ZjStream job. A Rust mutex serializes initialization and complete print streams. Later jobs reuse initialized firmware state until service restart, target change, initialization failure, or a partial stream failure invalidates it.

The ACL firmware is a separate third-party payload and is not covered by the GPL license for the project's adapted source code. See `NOTICE`.

## Security and compatibility

- Config file is root-owned and mode 0600.
- Host and port are validated in the privileged helper, not only in the UI.
- IPP listener binds to loopback.
- No remote configuration endpoint is enabled.
- Current target is Apple Silicon and macOS 13+; each future macOS release needs validation.
- Package and Utility are ad-hoc signed and not notarized.

## Validation gates

- Rust library tests pass for `aarch64-apple-darwin`.
- PAPPL starts with no configured target and answers local IPP requests.
- Installer payload contains the PAPPL executable, required runtime libraries, firmware payload, Utility, and LaunchDaemon plist.
- Installer scripts are syntactically valid and the runner can install/uninstall the package.
- Utility configuration updates the target and restarts an already-loaded LaunchDaemon safely.
- Queue URI remains local after target changes.
- Physical test pages, multi-page documents, repeated jobs, and printer power-cycle recovery are verified on actual hardware. Do not claim hardware validation from CI alone.

## Current baseline

Version 0.4.5 has a user-confirmed two-consecutive-page hardware test. Version 0.4.8 adds automatic cleanup of the obsolete CUPS queue and files during upgrade. The core JBIG1/ZjStream print engine remains unchanged; the 0.4.8 installer still requires target-Mac verification.
