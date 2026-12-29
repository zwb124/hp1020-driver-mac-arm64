# Printer Application migration plan

## Goal

Replace the legacy PPD + CUPS filter + custom backend integration with a standalone ARM64 IPP Everywhere Printer Application, while preserving the working HP 1020 raster/JBIG/ZjStream and Apple ACL firmware implementation.

The existing legacy package has passed one physical print test on an Apple Silicon Mac through a CM428 RAW TCP 9100 connection (2026-12-28). Do not remove or silently replace that path until the Printer Application passes the same hardware test.

## Proposed architecture

```text
macOS print dialog / lp
        |
        | IPP Everywhere (localhost)
        v
HP1020 Printer Application (PAPPL, ARM64)
        |
        | PWG Raster / Apple Raster page callbacks
        v
Rust HP 1020 engine
  - monochrome row/page conversion
  - JBIG1 encoding
  - ZjStream framing
  - Apple ACL firmware framing
        |
        | TCP RAW / AppSocket :9100
        v
CM428 USB print server
        |
        v
HP LaserJet 1020 / 1020 Plus
```

PAPPL is designed for Printer Applications, provides an embedded IPP Everywhere service, supports macOS as a host, and supports AppSocket/JetDirect network devices. See the PAPPL project README and OpenPrinting's Printer Application documentation.

## Design decisions

1. **PAPPL, not a custom IPP server.** Reuse the framework's IPP, DNS-SD, job management, media capabilities, and device handling instead of implementing those protocols ourselves.
2. **Keep the Rust engine.** Do not rewrite the already-tested ZjStream/JBIG/firmware logic in C. Add a narrow C ABI or a small C adapter around a Rust static library.
3. **Use standard raster input.** Advertise a monochrome 600 dpi raster capability. The PAPPL raster callback supplies page options and raster lines; the adapter must validate the actual bit depth, polarity, stride, orientation, and resolution before passing data to Rust.
4. **Keep firmware transfer inside the application.** Use the same Apple ACL framing and two-stage device sequence proven by the legacy path. Determine whether PAPPL's device abstraction can close/reopen the AppSocket device cleanly between firmware and print data. If not, implement a dedicated socket transport inside the Printer Application process, not a CUPS backend.
5. **Driverless macOS queue.** The application exposes an IPP endpoint. macOS adds it as an IPP printer using the driverless/everywhere model. The app itself owns the printer configuration (CM428 host and port).
6. **Separate install locations and service identity.** Install the app, its configuration, and its launchd service separately from the legacy CUPS filter/backend paths. Do not overwrite or remove the working `HP_LaserJet_1020` queue during development.
7. **Preserve rollback.** Keep the existing `.pkg` and its uninstall/configure scripts until the new package has passed all gates below.

## Pinned framework and macOS compatibility spike (first implementation gate)

- Initial framework pin: PAPPL 1.4.10 (released 2025-12-26).
- Target host reported by the first tester: macOS 27.3.1, CUPS 2.3.4, Apple Command Line Tools active; full Xcode is not installed.
- PAPPL 1.4 documentation says CUPS 2.2+; the current PAPPL development documentation has moved to CUPS 2.5/libcups 3.0. Keep the spike on 1.4.10 and verify it against the actual host before adopting newer PAPPL.

### Actual host diagnostic (2026-12-28)

The user ran `packaging/check-pappl-build-env.sh` on the target Mac. Confirmed:

- macOS 27.3.1 (build 26C91), `arm64`.
- Apple Clang 21.0.0.3 and GNU Make 3.81 are available through Command Line Tools.
- System CUPS is 2.3.4; `cups-config` reports `-lcups`.
- Homebrew and `pkg-config` are not installed.
- PAPPL is not installed yet, as expected.

This is enough to proceed with a command-line build-toolchain setup; do not ask the user to install full Xcode at this stage. PAPPL's v1.4 documentation lists CUPS 2.2+ and pkg-config as requirements, and documents OpenSSL 1.1+ (or another supported TLS library). The system CUPS 2.3.4 therefore meets the documented version floor, subject to actual configure, link, and runtime tests.

### Minimal dependency strategy

Use Homebrew only for build-time dependency management; do not install PAPPL globally or replace system CUPS.

- Required for the next build step: `pkgconf` (provides the `pkg-config` executable) and `openssl@3`.
- Do not install `libusb`: this printer is reached through the CM428 network print server, not a local USB device.
- JPEG and PNG support are optional in PAPPL and are not needed for the first monochrome PWG/Apple Raster IPP test. Revisit only if a required input format or feature needs them.
- Keep all build outputs under a project-local build/staging directory. Never write to `/System/Library`, overwrite Apple's `/usr/lib`, or run an unrestricted `sudo make install`.

After Homebrew and the two required formulae are installed, rerun the diagnostic script. Then download and verify the pinned PAPPL 1.4.10 source archive, configure it with explicit ARM64 and dependency paths, build it, run `testsuite/testpappl`, and create a minimal local-only Printer Application. Do not start hardware printing until the IPP attributes and job callback have been verified.

Before writing the full adapter, build a minimal PAPPL executable on the target macOS SDK and confirm:

- Pin PAPPL **1.4.10** for the first macOS compatibility spike. The PAPPL 1.4 documentation lists CUPS 2.2 or later as supported, so the reported macOS CUPS 2.3.4 meets that documented minimum. Do not use current PAPPL master for this spike: its newer requirements are CUPS 2.5 or libcups 3.0. Verify the exact 1.4.10 configure/build against this Mac before choosing the final packaging/linkage model.
- The executable starts under launchd as a background service and binds only the intended local IPP endpoint by default.
- macOS can add the advertised/local IPP queue with the driverless `everywhere` model.
- A test IPP job reaches the PAPPL job callback.
- DNS-SD advertisement is optional for the first local-only test and does not create an unwanted network-visible service.

Use the macOS-provided CUPS 2.3.4 only if PAPPL 1.4.10's configure checks and a runtime smoke test pass. If not, build a private compatible dependency set and bundle it inside the application. Never replace files under `/System/Library` or overwrite Apple's `/usr/lib` libraries.

## Rust/C boundary

Preferred shape:

- Build the existing Rust crate as a static library for `aarch64-apple-darwin`.
- Add a small C PAPPL driver that owns PAPPL callbacks and IPP capabilities.
- Use explicit opaque job/page handles across the C ABI; avoid exposing Rust-owned vectors or strings directly.
- Pass one monochrome page at a time (or bounded row chunks) to Rust. Avoid retaining an entire multi-page job in memory.
- Surface Rust errors as stable error codes and log useful details through PAPPL.

The current `zjs::Writer::page` accepts a complete page bitmap. For the first safe adapter, collect one page at a time with checked dimensions/stride and a strict memory limit, then encode and release it at page end. A later streaming JBIG implementation can reduce memory if needed.

## Device transport

The app must preserve the behavior validated on CM428:

1. Connect to configured host and port (default 9100).
2. Send the Apple ACL wrapper as a dedicated firmware transfer.
3. Close the firmware session and wait for printer initialization.
4. Open a fresh RAW TCP session and send the complete ZjStream job.
5. Treat short writes, connection errors, and timeouts as job failures; never report success merely because the IPP job was accepted.

Firmware re-upload policy initially remains conservative: send on each job until a reliable printer firmware-version query is available for this network print-server path. Do not infer firmware state from an empty PJL INFO ID response.

## Capabilities in first release

- Monochrome only.
- 600 x 600 dpi.
- A4, Letter, and Legal initially; add other sizes only after checking raster dimensions and physical output.
- One-sided printing.
- Toner density 1-5 and economy mode, if PAPPL vendor options can be represented and reliably mapped.
- No duplex, color, finishing, or unsupported status reporting.

## Validation gates

1. **Build gate:** reproducible ARM64 build and unit tests; no x86_64 runtime dependency.
2. **IPP gate:** query printer attributes and submit a test raster job from macOS without a PPD.
3. **Conversion gate:** compare raster dimensions and output against known-good legacy path.
4. **Transport gate:** prove firmware and print data are sent in separate sessions to CM428.
5. **Hardware gate:** print test page, A4 document, multi-page document, and repeat job after printer power cycle.
6. **Lifecycle gate:** launchd start/stop/restart, sleep/wake, app upgrade/uninstall, and queue re-add.
7. **Rollback gate:** legacy queue and package continue to work untouched.

Only after all gates pass should a new version become the recommended installer. The legacy package remains documented as a fallback for macOS releases that continue to support classic CUPS drivers.

## Upstream references

- PAPPL: https://github.com/michaelrsweet/pappl
- PAPPL documentation: https://www.msweet.org/pappl/
- OpenPrinting Printer Application overview: https://openprinting.org/documentation/01-printer-application
- OpenPrinting CUPS driver transition: https://www.openprinting.org/cups/drivers.html


## Implemented adapter foundation (2026-12-28)

The first implementation slice is now committed on this branch:

- The Rust crate builds both as the existing Rust library and as a native static library for the C/PAPPL adapter.
- `include/hp1020_ffi.h` defines an opaque job API: create a ZjStream job, append validated 1-bit monochrome pages, finish to an owned byte buffer, and release resources.
- The Rust FFI validates page dimensions, stride, buffer length, and resolution before handing a page to the existing JBIG/ZjStream writer. FFI boundaries catch Rust panics and return stable error codes.
- The FFI transport sends the Apple ACL firmware in its own TCP session, closes that session, waits five seconds, then sends the completed ZjStream job over a new TCP session. It uses the same two-session sequence as the hardware-tested legacy backend.
- A GitHub Actions workflow now builds pinned PAPPL 1.4.10 on an Apple Silicon macOS 15 runner, runs PAPPL's test suite, runs the existing Rust tests for `aarch64-apple-darwin`, and uploads the staged framework as an engineering artifact.

This is infrastructure and engine integration groundwork, not yet an end-user installer. The PAPPL printer driver callbacks, page-format validation, service lifecycle, configuration UI/host setting, and signed/notarized-or-unsigned installer packaging remain to be implemented and verified. The workflow result must be green before proceeding to the next integration gate.
