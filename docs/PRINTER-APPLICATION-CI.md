# Cloud build pipeline

The printer-application branch builds on GitHub-hosted Apple Silicon macOS runners. The standard macos-15 label is ARM64; the workflow verifies uname -m before compiling.

## Current first gate

- Pin upstream PAPPL at tag v1.4.10.
- Install only build-time pkgconf and openssl@3 on the ephemeral CI runner.
- Configure PAPPL with a project-local prefix under .build/; no system-wide make install.
- Run PAPPL's test suite with make check.
- Run the existing Rust engine test suite for aarch64-apple-darwin.
- Upload the staged PAPPL framework and a build manifest as a short-lived CI artifact.

This gate deliberately does not produce or publish an installer yet. The standalone Printer Application executable, its raster callbacks, the firmware/network transport, launchd service, and installer must be implemented and tested before a .pkg can be called installable. The existing legacy package and queue are not modified by this workflow.

## Why macOS-15

GitHub documents macos-15 as an Apple Silicon M1 runner. The workflow still checks the architecture at runtime and fails closed if the runner is not ARM64.

## Artifact policy

CI artifacts are engineering outputs, not end-user installers. A user-facing .pkg will be produced only after the application itself links, starts, answers IPP requests, accepts raster jobs, and passes the printer-specific transport tests.
