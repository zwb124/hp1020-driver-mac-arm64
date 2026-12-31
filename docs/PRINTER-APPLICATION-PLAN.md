# Printer Application migration and configuration plan

## Goal

Use a standalone ARM64 IPP Everywhere Printer Application for HP LaserJet 1020 / 1020 Plus. The installer must never contain or assume a physical printer IP address. Users configure the CM428 (or another RAW TCP print server) after installation, and can change its address later without reinstalling the package or recreating the macOS queue.

## Architecture

    macOS print dialog
          |
          | IPP Everywhere: 127.0.0.1:8631
          v
    PAPPL Printer Application
          |
          | stable PAPPL device URI: hp1020://primary
          | reads current host/port for each job
          v
    HP1020 transport + Rust raster/JBIG1/ZjStream engine
          |
          | ACL firmware session, then separate ZjStream session
          v
    CM428 RAW TCP endpoint: user-configured IPv4:port
          |
          v
    HP LaserJet 1020 / 1020 Plus

The SwiftUI setup utility tests the selected TCP endpoint, then invokes a fixed root-owned helper through the macOS administrator authorization dialog. The helper atomically writes the protected configuration, restarts the service, and creates or updates the local driverless IPP queue.

## Non-negotiable configuration properties

1. No physical printer IP is compiled into the binary, package scripts, launchd plist, or initial configuration.
2. Fresh installation creates no physical-printer queue. The user must enter the address after installation.
3. The macOS CUPS queue always targets the local IPP URI ipp://127.0.0.1:8631/ipp/print.
4. The PAPPL device URI is stable (hp1020://primary) and does not contain the CM428 IP.
5. The actual host and port are read from a root-owned configuration file for every print job.
6. Changing the host/port does not change the local IPP URI or the stable PAPPL device URI. The existing macOS queue therefore remains valid.
7. A marker file records that the user has configured the device. Subsequent package upgrades preserve the user's configuration, PAPPL state, and CUPS queue. The one-time migration from earlier builds removes the baked-in default target.
8. The configuration helper is local and administrator-authorized; no network-accessible setup web page is enabled.

## UI workflow

- Install the package.
- Open Applications → HP1020 Printer Utility.
- Enter the CM428 IPv4 address and RAW TCP port (default 9100).
- Test TCP connectivity.
- Save and add; approve the macOS administrator prompt.
- The helper writes configuration, restarts PAPPL, and creates/updates the driverless queue.
- For an IP change, repeat the same steps with the new address. No reinstall or queue deletion is required.

## Security

- The config file is root-owned and mode 0600.
- The helper validates the host and port independently of the UI.
- The app passes host and port as separate AppleScript arguments; shell arguments are quoted by AppleScript.
- The IPP listener binds only to loopback.
- The service does not expose a remote configuration API.
- The package is currently an ad-hoc signed engineering build; Developer ID signing and notarization remain separate release work.

## Device transport

1. Resolve current target host/port from the protected config at job-send time.
2. Send Apple ACL firmware in its dedicated TCP session.
3. Close that session and wait for printer initialization.
4. Open a fresh RAW TCP session and send the complete ZjStream job.
5. Treat short writes, connection errors, and timeouts as job failures.

## Validation gates

- Native SwiftUI app compiles for arm64 on the macOS CI runner.
- Fresh package contains no network-host.conf and no default CM428 IP.
- Service starts on first install with no physical printer target and no network printer queue.
- Setup utility TCP test correctly handles reachable and unreachable endpoints.
- Administrator-authorized helper writes the config atomically and starts/restarts the service.
- CUPS queue is created using IPP Everywhere and targets localhost only.
- Change the physical host/port and verify that the queue URI stays unchanged while a new print job reaches the new address.
- Verify configuration and queue survive Mac restart and package upgrade.
- Physically print a test page, multi-page document, and repeat job after printer power cycle through the CM428.
- Do not mark a new version hardware validated until the user confirms actual paper output.

## Known validated foundation

Version 0.3.8 was physically tested by the user on an Apple Silicon Mac through a UGREEN CM428 to an HP LaserJet 1020 Plus. This is the known-good print-engine foundation. Version 0.4.3 remains an engineering target until its new configuration and queue lifecycle pass the validation gates above.


## 0.4.4 release validation record (2026-12-31)

- User-confirmed physical print test passed on Apple Silicon + UGREEN CM428 + HP LaserJet 1020 Plus.
- The correct configured print-server target is the CM428 address entered in HP1020 Printer Utility; the package itself contains no fixed IP.
- LaunchDaemon registration fix explicitly enables the service before bootstrap.
- CI package-install integration check is included in the workflow and must pass for the release artifact.
