# PAPPL Printer Application build and release pipeline

The only supported product is the native Apple Silicon PAPPL Printer Application. The workflow runs on a native macOS ARM64 GitHub Actions runner after changes are pushed to `main`, or when manually dispatched. It does not run a second full package build for pull requests.

## Build and validation

1. Verify the canonical version in `VERSION` and `Cargo.toml`.
2. Build pinned PAPPL 1.4.10 with USB support.
3. Run the Rust library test suite for `aarch64-apple-darwin`.
4. Link the PAPPL C adapter against the Rust static library.
5. Smoke-test fresh unconfigured startup, local IPP attributes, and the relocated executable.
6. Compile the native SwiftUI Utility and render/check its app icon and bundle version.
7. Build the macOS installer, inspect its scripts and payload, verify relocatable dylibs, install it on the runner, and confirm LaunchDaemon registration and IPP listener startup.
8. Generate a SHA-256 checksum and upload a short-lived Actions artifact.

## Release

A successful main-branch build publishes a versioned GitHub Release with the installer package and its `.sha256` checksum. The release tag is `vVERSION`, where VERSION comes from the root `VERSION` file.

Pull requests do not trigger a duplicate full installer build. Merge the complete task scope to `main` once; the main-branch workflow performs the unified package build.

## Limits

CI verifies compilation, packaging, service lifecycle on the runner, and IPP protocol behavior. It cannot verify paper output on the user's physical printer. Hardware validation is recorded only after a user confirms actual printed pages.

The installer is currently ad-hoc signed, not Developer ID signed or notarized. The bundled Apple ACL firmware is a separate third-party component; see the root `NOTICE` and installed `FIRMWARE-NOTICE.txt`.
