#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"

[[ "$(uname -s)" == Darwin && "$(uname -m)" == arm64 ]] || { echo "Installer packaging requires native Apple Silicon macOS." >&2; exit 2; }
PKGROOT="$ROOT/.build/pkgroot"
APPROOT="$PKGROOT/Library/Printers/HP1020Printer"
BIN="$APPROOT/bin"
LIB="$APPROOT/lib"
SCRIPTS="$ROOT/packaging/pkg-scripts"
PAPPL_STAGE="$ROOT/.build/pappl-1.4.10/stage"

: "${HP1020_IPP_PORT:=8631}"
: "${HP1020_VERSION:=0.4.0}"

if [[ ! -x "$ROOT/.build/bin/hp1020-printer-app" ]]; then
  echo "Missing compiled Printer Application binary." >&2
  exit 2
fi
rm -rf "$PKGROOT"
mkdir -p "$BIN" "$LIB" "$APPROOT/firmware" "$APPROOT" "$PKGROOT/Library/LaunchDaemons"
cat > "$BIN/configure-cups-queue" <<'QUEUE'
#!/bin/bash
set -euo pipefail
QUEUE_NAME="${1:-HP1020_Printer_Application}"
IPP_PORT="${HP1020_IPP_PORT:-8631}"
PRINTER_URI="${2:-ipp://127.0.0.1:${IPP_PORT}/ipp/print}"
if ! /usr/bin/nc -z -w 2 127.0.0.1 "$IPP_PORT"; then
  echo "HP1020 Printer Application is not listening on 127.0.0.1:$IPP_PORT" >&2
  exit 1
fi
/usr/sbin/lpadmin -p "$QUEUE_NAME" -E -v "$PRINTER_URI" -m everywhere -D "HP LaserJet 1020 (PAPPL)"
/usr/bin/lpstat -p "$QUEUE_NAME"
/usr/bin/lpstat -v "$QUEUE_NAME"
QUEUE
chmod 0755 "$BIN/configure-cups-queue"
bash -n "$BIN/configure-cups-queue"
install -m 0755 "$ROOT/.build/bin/hp1020-printer-app" "$BIN/hp1020-printer-app"

# Bundle the exact ACL firmware as a package payload; never source it from the target Mac.
FW_REPO="$ROOT/.build/hp1020-firmware-source"
FW_COMMIT="f9d2f7e2a22b7bfb80d4cb51e42de61c88f7dfdc"
FW_BLOB="3eeab9a547ba0f2b780bf1dbf35d8a04f1a903df"
rm -rf "$FW_REPO"
git clone --quiet https://github.com/anxkhn/hp1020-driver-mac.git "$FW_REPO"
git -C "$FW_REPO" checkout --quiet --detach "$FW_COMMIT"
ACTUAL_FW_BLOB="$(git -C "$FW_REPO" rev-parse HEAD:hp1020.acl)"
[[ "$ACTUAL_FW_BLOB" == "$FW_BLOB" ]] || { echo "HP 1020 ACL firmware source integrity check failed: $ACTUAL_FW_BLOB" >&2; exit 2; }
install -m 0644 "$FW_REPO/hp1020.acl" "$APPROOT/firmware/hp1020.acl"
[[ -s "$APPROOT/firmware/hp1020.acl" ]] || { echo "Bundled HP 1020 ACL firmware is missing." >&2; exit 2; }
cat > "$APPROOT/FIRMWARE-NOTICE.txt" <<'NOTICE'
HP LaserJet 1020 ACL initialization firmware.
Bundled from anxkhn/hp1020-driver-mac, pinned source commit
f9d2f7e2a22b7bfb80d4cb51e42de61c88f7dfdc (hp1020.acl).
All rights remain with the respective original rights holders.
NOTICE
chmod 0644 "$APPROOT/FIRMWARE-NOTICE.txt"

OPENSSL_PREFIX="$(brew --prefix openssl@3)"
bash "$ROOT/packaging/bundle-runtime.sh" "$ROOT" "$BIN" "$LIB" "$PAPPL_STAGE" "$OPENSSL_PREFIX" "$(brew --prefix libusb)"

cat > "$PKGROOT/Library/LaunchDaemons/com.zwb124.hp1020-printer-app.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>com.zwb124.hp1020-printer-app</string>
  <key>ProgramArguments</key>
  <array>
    <string>/Library/Printers/HP1020Printer/bin/hp1020-printer-app</string>
    <string>--acl</string><string>/Library/Printers/HP1020Printer/firmware/hp1020.acl</string>
    <string>--state</string><string>/Library/Application Support/HP1020Printer</string>
    <string>--ipp-port</string><string>$HP1020_IPP_PORT</string>
  </array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>StandardOutPath</key><string>/var/log/hp1020-printer-app.log</string>
  <key>StandardErrorPath</key><string>/var/log/hp1020-printer-app.log</string>
</dict>
</plist>
EOF
chmod 0644 "$PKGROOT/Library/LaunchDaemons/com.zwb124.hp1020-printer-app.plist"

mkdir -p "$SCRIPTS"
cat > "$SCRIPTS/postinstall" <<'POST'
#!/bin/bash
set -euo pipefail
APPROOT="/Library/Printers/HP1020Printer"
ACL_DST="$APPROOT/firmware/hp1020.acl"
LABEL="com.zwb124.hp1020-printer-app"
PLIST="/Library/LaunchDaemons/com.zwb124.hp1020-printer-app.plist"
QUEUE="HP1020_Printer_Application"
IPP_PORT=8631
LPADMIN_LOG="/var/log/hp1020-printer-app-install.log"

# Third-party dylibs and ACL firmware are payload files, not host prerequisites.
if [ ! -s "$ACL_DST" ]; then
  echo "ERROR: bundled HP 1020 ACL firmware is missing: $ACL_DST" >&2
  exit 1
fi
if [ ! -s "$APPROOT/lib/libpappl.1.dylib" ]; then
  echo "ERROR: bundled PAPPL runtime library is missing." >&2
  ls -la "$APPROOT/lib" >&2 || true
  exit 1
fi

chown -R root:wheel "$APPROOT"
chmod 0755 "$APPROOT/bin/hp1020-printer-app"
chmod 0644 "$ACL_DST"
/usr/bin/codesign --verify --deep --strict --verbose=2 "$APPROOT/bin/hp1020-printer-app"
for dylib in "$APPROOT"/lib/*.dylib; do
  [ -f "$dylib" ] || continue
  /usr/bin/codesign --verify --strict --verbose=2 "$dylib"
done

launchctl bootout system "$PLIST" >/dev/null 2>&1 || true
launchctl bootstrap system "$PLIST"
launchctl kickstart -k "system/$LABEL"

: > "$LPADMIN_LOG"
READY=0
i=0
while [ "$i" -lt 60 ]; do
  if /usr/bin/nc -z -w 1 127.0.0.1 "$IPP_PORT" >/dev/null 2>&1; then READY=1; break; fi
  if ! launchctl print "system/$LABEL" >/dev/null 2>&1; then break; fi
  i=$((i + 1))
  sleep 1
done
if [ "$READY" -ne 1 ]; then
  echo "ERROR: HP1020 Printer Application did not open 127.0.0.1:$IPP_PORT." >&2
  launchctl print "system/$LABEL" >&2 || true
  /usr/bin/tail -100 /var/log/hp1020-printer-app.log >&2 || true
  exit 1
fi

# Preserve the existing 0.3.8 CUPS queue on upgrade. A fresh install has no
# printer until the user adds a USB device or network address in PAPPL.
if /usr/bin/lpstat -p "$QUEUE" >/dev/null 2>&1; then
  echo "Keeping existing CUPS queue $QUEUE; PAPPL device selection is managed separately." >>"$LPADMIN_LOG"
else
  echo "No CUPS queue created yet. Add a printer at http://127.0.0.1:$IPP_PORT/ then run $APPROOT/bin/configure-cups-queue." >>"$LPADMIN_LOG"
fi
exit 0
POST
chmod 0755 "$SCRIPTS/postinstall"

cat > "$SCRIPTS/preinstall" <<'PRE'
#!/bin/bash
set -e
# Keep the existing legacy PPD/filter/backend queue intact.
exit 0
PRE
chmod 0755 "$SCRIPTS/preinstall"
test -x "$SCRIPTS/postinstall"
test -x "$SCRIPTS/preinstall"
bash -n "$SCRIPTS/postinstall" "$SCRIPTS/preinstall"
if grep -nE '^[[:space:]]*/usr/sbin/accept([[:space:]]|$)' "$SCRIPTS/postinstall"; then
  echo "Installer must not depend on the removed macOS accept utility." >&2
  exit 2
fi

mkdir -p "$ROOT/.build"
pkgbuild --root "$PKGROOT" --scripts "$SCRIPTS" \
  --identifier com.zwb124.hp1020-printer-app \
  --version "$HP1020_VERSION" \
  --install-location / \
  "$ROOT/.build/HP1020-Printer-Application-$HP1020_VERSION-arm64.pkg"

# pkgutil on macOS does not provide a --scripts option. Expand the flat package
# and verify the actual executable installer scripts embedded in its Scripts dir.
PKG_EXPANDED="$ROOT/.build/pkg-script-audit"
rm -rf "$PKG_EXPANDED"
pkgutil --expand-full "$ROOT/.build/HP1020-Printer-Application-$HP1020_VERSION-arm64.pkg" "$PKG_EXPANDED"
test -x "$PKG_EXPANDED/Scripts/preinstall"
test -x "$PKG_EXPANDED/Scripts/postinstall"
ls -l "$PKG_EXPANDED/Scripts"

PAYLOAD_LIST="$(pkgutil --payload-files "$ROOT/.build/HP1020-Printer-Application-$HP1020_VERSION-arm64.pkg")"
printf '%s\n' "$PAYLOAD_LIST" | grep -q 'Library/Printers/HP1020Printer/firmware/hp1020.acl'
printf '%s\n' "$PAYLOAD_LIST" | grep -q 'Library/Printers/HP1020Printer/lib/libpappl.1.dylib'
printf '%s\n' "$PAYLOAD_LIST" | grep -q 'Library/Printers/HP1020Printer/bin/configure-cups-queue'
printf '%s\n' "$PAYLOAD_LIST" | grep -q 'Library/LaunchDaemons/com.zwb124.hp1020-printer-app.plist'
echo "$PAYLOAD_LIST" | grep 'HP1020Printer' | sort

file "$ROOT/.build/HP1020-Printer-Application-$HP1020_VERSION-arm64.pkg"
shasum -a 256 "$ROOT/.build/HP1020-Printer-Application-$HP1020_VERSION-arm64.pkg"
