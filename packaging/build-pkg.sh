#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
VERSION="$(tr -d '[:space:]' < "$ROOT/VERSION")"
[[ "$VERSION" =~ ^[0-9]+\\.[0-9]+\\.[0-9]+$ ]]
CARGO_VERSION="$(sed -n 's/^version="\\([^"]*\\)"/\\1/p' Cargo.toml | head -n 1)"
[[ "$CARGO_VERSION" == "$VERSION" ]] || { echo "Version mismatch: Cargo.toml=$CARGO_VERSION, VERSION=$VERSION" >&2; exit 2; }
T="aarch64-apple-darwin"
cargo build --release --target "$T"
cargo test --target "$T"
W="$(mktemp -d)"
trap 'rm -rf "$W"' EXIT
P="$W/root"
S="$W/scripts"
mkdir -p "$P/usr/libexec/cups/filter" "$P/usr/libexec/cups/backend" "$P/Library/Printers/PPDs/Contents/Resources" "$P/Library/Printers/hp1020/firmware" "$S"
install -m 0755 "target/$T/release/rastertozjs" "$P/usr/libexec/cups/filter/rastertozjs"
install -m 0700 "target/$T/release/hp1020net" "$P/usr/libexec/cups/backend/hp1020net"
install -m 0644 ppd/hp1020-network.ppd "$P/Library/Printers/PPDs/Contents/Resources/HP LaserJet 1020 Network.ppd"
install -m 0755 packaging/configure-printer.sh "$P/Library/Printers/hp1020/configure-printer.sh"
install -m 0755 packaging/uninstall.sh "$P/Library/Printers/hp1020/uninstall.sh"
install -m 0755 packaging/postinstall "$S/postinstall"
mkdir -p dist
pkgbuild --root "$P" --scripts "$S" --identifier io.github.zwb124.hp1020-driver-mac-arm64 --version "$VERSION" --install-location / --ownership recommended "dist/HP-LaserJet-1020-ARM64-$VERSION.pkg"
