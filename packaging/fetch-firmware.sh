#!/bin/bash
set -euo pipefail
DEST="${1:-/Library/Printers/hp1020/firmware}"
URL="https://www.openprinting.org/download/printdriver/auxfiles/HP/plugins/hp_laserjet_1020.plugin"
SHA="9a6d03c858d9cf64ba86fdbe6cf0beec1297d2e45e606162b19f3857efae4ff4"
T="$(mktemp -d)";trap 'rm -rf "$T"' EXIT;mkdir -p "$DEST" "$T/x"
curl -fL --retry 3 "$URL" -o "$T/p";gunzip -c "$T/p"|tar -xf - -C "$T/x" hp_laserjet_1020.fw.gz
gunzip -c "$T/x/hp_laserjet_1020.fw.gz" > "$T/fw";echo "$SHA  $T/fw"|shasum -a 256 -c -
install -m 0644 "$T/fw" "$DEST/hp_laserjet_1020.fw"
