# PAPPL Printer Application implementation status

## Current version: 0.4.8

The PAPPL Printer Application is the only supported product. The legacy CUPS PPD, filter, backend, Rust command-line programs, and their packaging/build workflow have been removed. The former Rust CUPS raster parser was used only by the deleted filter and has also been removed. The Rust JBIG1, ZjStream, firmware framing, and FFI transport modules remain because the PAPPL adapter uses them directly.

## Runtime components

- PAPPL 1.4.10 provides the IPP Everywhere Printer Application.
- `src/printer_app.c` receives monochrome PWG raster pages through PAPPL callbacks.
- Rust FFI owns the ZjStream job and delegates page encoding to the JBIG1/ZjStream engine.
- The network transport loads ACL firmware on demand and serializes initialization with complete print streams.
- SwiftUI HP1020 Printer Utility configures the physical RAW TCP endpoint and supports manual firmware reinitialization.
- A root-owned LaunchDaemon runs the Printer Application on loopback IPP port 8631.

## Installer lifecycle

- Fresh install starts the service without a configured physical printer or pre-created physical queue.
- Upgrade preinstall stops the existing canonical LaunchDaemon and removes the obsolete HP1020 CUPS queue, PPD, filter, backend, and project-specific driver directory before payload replacement; it does not migrate or retain the old driver.
- The Utility's privileged configuration helper atomically updates the network target, stops an already-loaded service, enables and bootstraps the plist, kickstarts the service, and ensures the local IPP Everywhere queue exists.
- Complete uninstall removes the application, service, queue, persistent state, and known obsolete CUPS driver remnants.
- Preserve-state uninstall removes the application and service but retains the current PAPPL network target and state.

## Validation status

- 0.4.5 print-engine baseline: user confirmed two consecutive physical test pages.
- 0.4.6 Utility icon and bundle version: verified by the CI packaging checks.
- 0.4.8: source cleanup and installer lifecycle changes are awaiting the unified main-branch CI build and target-Mac installation test.

## Release limitations

The installer and Utility are ad-hoc signed, not Developer ID signed or notarized. CI can validate compilation, package contents, LaunchDaemon startup, and IPP protocol behavior, but only the user can confirm physical paper output on the target printer.
