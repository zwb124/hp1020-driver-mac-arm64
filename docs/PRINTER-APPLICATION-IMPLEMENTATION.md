# Printer Application implementation status

The branch now contains an initial end-to-end implementation path:

- PAPPL 1.4.10 is pinned and built in an Apple Silicon CI job (currently using the macOS 26 ARM64 runner to avoid macOS 15 capacity delays).
- The Rust library exposes a C ABI for page conversion, ZjStream finalization, and the separate Apple ACL / print-data TCP sessions.
- `src/printer_app.c` registers a PAPPL custom device scheme, accepts 1-bit monochrome raster pages, converts each page through the existing Rust encoder, and sends the completed job to the configured RAW TCP endpoint.
- The CI workflow compiles the native ARM64 executable and creates a macOS `.pkg` candidate.
- The installer reuses an existing Apple `hp1020.acl` at install time: it first checks the Apple HP driver bundle, then falls back to `/Library/Printers/hp1020/firmware/hp1020.acl` installed by this project's working legacy driver. The firmware is not redistributed.
- The installer stages PAPPL under the exact ABI install-name referenced by the executable (`libpappl.1.dylib`), rather than assuming the build output filename is the runtime name. CI verifies the dependency and starts the relocatable executable from the staged package tree.
- The package creates a separate driverless CUPS queue named `HP1020_Printer_Application`. It does not remove or alter the legacy queue.

## Important validation status

This is not yet a release. The C adapter and package scripts still require a successful GitHub Actions compile, followed by verification of the PAPPL service startup, IPP Everywhere queue creation, runtime dynamic-library loading from the staged package tree, and a physical print on the HP LaserJet 1020 Plus / CM428. An unsigned engineering package must not be mistaken for a signed/notarized public release.

The initial package defaults to the currently configured CM428 endpoint `10.164.16.91:9100` and the PAPPL IPP port `8631`. The endpoint will be made configurable before a general release.


The workflow also starts the compiled application against a loopback test endpoint and issues an IPP Get-Printer-Attributes request before creating the package. This checks that the service binds, exposes its IPP printer resource, and reports the expected model without requiring the physical printer to be attached to the CI runner.
