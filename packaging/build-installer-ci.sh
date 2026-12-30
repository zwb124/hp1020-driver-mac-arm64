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
: "${HP1020_VERSION:=0.4.2}"
: "${HP1020_NETWORK_HOST:=10.164.16.91}"
: "${HP1020_NETWORK_PORT:=9100}"

if [[ ! -x "$ROOT/.build/bin/hp1020-printer-app" ]]; then
  echo "Missing compiled Printer Application binary." >&2
  exit 2
fi
rm -rf "$PKGROOT"
mkdir -p "$BIN" "$LIB" "$APPROOT/firmware" "$APPROOT" "$PKGROOT/Library/LaunchDaemons"
cat > "$BIN/configure-network-printer" <<'CONFIG'
#!/bin/bash
set -euo pipefail
if [[ "$#" -lt 1 || "$#" -gt 2 ]]; then
  echo "Usage: sudo $0 HOST [PORT]" >&2
  echo "Use 'usb' to switch to direct USB discovery." >&2
  exit 2
fi
CONFIG_FILE="/Library/Application Support/HP1020Printer/network-host.conf"
if [[ "$1" == "usb" ]]; then
  /bin/rm -f "$CONFIG_FILE"
else
  HOST="$1"
  PORT="${2:-9100}"
  case "$PORT" in *[!0-9]*|'') echo "Invalid port" >&2; exit 2;; esac
  [[ "$PORT" -ge 1 && "$PORT" -le 65535 ]] || { echo "Invalid port" >&2; exit 2; }
  [[ "$HOST" != *[!a-zA-Z0-9.-]* && -n "$HOST" ]] || { echo "Invalid host" >&2; exit 2; }
  /usr/bin/install -d -o root -g wheel -m 0755 "$(dirname "$CONFIG_FILE")"
  printf '%s:%s\n' "$HOST" "$PORT" > "$CONFIG_FILE"
  /usr/sbin/chown root:wheel "$CONFIG_FILE"
  /bin/chmod 0644 "$CONFIG_FILE"
fi
/usr/bin/launchctl kickstart -k system/com.zwb124.hp1020-printer-app
echo "HP1020 printer target updated. Add ipp://127.0.0.1:${HP1020_IPP_PORT:-8631}/ipp/print in macOS Printers & Scanners."
CONFIG
chmod 0755 "$BIN/configure-network-printer"
bash -n "$BIN/configure-network-printer"
mkdir -p "$PKGROOT/Library/Application Support/HP1020Printer"
if [[ -n "$HP1020_NETWORK_HOST" ]]; then
  printf '%s:%s\n' "$HP1020_NETWORK_HOST" "$HP1020_NETWORK_PORT" > "$PKGROOT/Library/Application Support/HP1020Printer/network-host.conf"
  chmod 0644 "$PKGROOT/Library/Application Support/HP1020Printer/network-host.conf"
fi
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
    <string>--network-config</string><string>/Library/Application Support/HP1020Printer/network-host.conf</string>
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

# Preserve existing legacy CUPS queues during upgrade. The new service
# exposes an IPP Everywhere endpoint; no browser-based setup is required.
if [ -s "/Library/Application Support/HP1020Printer/network-host.conf" ]; then
  echo "HP1020 network target: $(cat "/Library/Application Support/HP1020Printer/network-host.conf")" >>"$LPADMIN_LOG"
else
  echo "HP1020 is configured for automatic direct-USB discovery." >>"$LPADMIN_LOG"
fi
echo "Add in System Settings > Printers & Scanners > Add Printer > IP: address 127.0.0.1:$IPP_PORT, protocol IPP, queue ipp/print." >>"$LPADMIN_LOG"
exit 0
POST
chmod 0755 "$SCRIPTS/postinstall"

cat > "$SCRIPTS/preinstall" <<'PRE'
#!/bin/bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
/bin/bash "$SCRIPT_DIR/uninstall-all.sh"
PRE
chmod 0755 "$SCRIPTS/preinstall"

cat > "$SCRIPTS/uninstall-all.sh" <<'UNINSTALL'
#!/bin/bash
set -euo pipefail
if [[ "$(/usr/bin/id -u)" -ne 0 ]]; then
  echo "Run this cleanup as root." >&2
  exit 1
fi

# Stop every known Printer Application service, including the side-by-side
# 0.4.2 test build and the canonical 0.3.8/canonical service.
for label in \
  com.zwb124.hp1020-printer-app \
  com.zwb124.hp1020-printer-app-0.4.1 \
  com.zwb124.hp1020-printer-app-0.4.2; do
  /bin/launchctl bootout "system/$label" >/dev/null 2>&1 || true
done

# Remove only the queues owned by this HP1020 project.
for queue in HP1020_Printer_Application HP_LaserJet_1020; do
  /usr/sbin/lpadmin -x "$queue" >/dev/null 2>&1 || true
done

# Remove launchd definitions from all known layouts.
for plist in \
  /Library/LaunchDaemons/com.zwb124.hp1020-printer-app.plist \
  /Library/LaunchDaemons/com.zwb124.hp1020-printer-app-0.4.1.plist \
  /Library/LaunchDaemons/com.zwb124.hp1020-printer-app-0.4.2.plist; do
  /bin/rm -f "$plist"
done

# Remove current and side-by-side Printer Application payloads/configuration.
for path in \
  /Library/Printers/HP1020Printer \
  /Library/Printers/HP1020Printer-0.4.1 \
  /Library/Printers/HP1020Printer-0.4.2 \
  "/Library/Application Support/HP1020Printer" \
  "/Library/Application Support/HP1020Printer-0.4.1" \
  "/Library/Application Support/HP1020Printer-0.4.2" \
  "/Library/Caches/com.zwb124.hp1020-printer-app" \
  "/Library/Preferences/com.zwb124.hp1020-printer-app"; do
  /bin/rm -rf "$path"
done

# Remove the older legacy CUPS PPD/filter/backend installation as requested.
# These paths are specific to the previous HP1020 driver project.
/bin/rm -rf /Library/Printers/hp1020
/bin/rm -f "/Library/Printers/PPDs/Contents/Resources/HP LaserJet 1020 Network.ppd"
/bin/rm -f /usr/libexec/cups/filter/rastertozjs
/bin/rm -f /usr/libexec/cups/backend/hp1020net

# Remove old runtime logs; postinstall creates fresh logs for 0.4.2.
 /bin/rm -f /var/log/hp1020-printer-app.log /var/log/hp1020-printer-app-install.log
/bin/rm -f /var/log/hp1020-printer-app-0.4.1.log /var/log/hp1020-printer-app-0.4.1-install.log
/bin/rm -f /var/log/hp1020-printer-app-0.4.2.log /var/log/hp1020-printer-app-0.4.2-install.log

# Forget receipts only; this does not remove files by itself.
/usr/sbin/pkgutil --forget com.zwb124.hp1020-printer-app >/dev/null 2>&1 || true
/usr/sbin/pkgutil --forget com.zwb124.hp1020-printer-app-0.4.1 >/dev/null 2>&1 || true
/usr/sbin/pkgutil --forget com.zwb124.hp1020-printer-app-0.4.2 >/dev/null 2>&1 || true

echo "Previous HP1020 application, legacy CUPS files, queues, services and logs removed."
UNINSTALL
chmod 0755 "$SCRIPTS/uninstall-all.sh"
bash -n "$SCRIPTS/preinstall" "$SCRIPTS/uninstall-all.sh"
test -x "$SCRIPTS/postinstall"
test -x "$SCRIPTS/preinstall"
test -x "$SCRIPTS/uninstall-all.sh"
bash -n "$SCRIPTS/postinstall" "$SCRIPTS/preinstall" "$SCRIPTS/uninstall-all.sh"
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
printf '%s\n' "$PAYLOAD_LIST" | grep -q 'Library/Printers/HP1020Printer/bin/configure-network-printer'
printf '%s\n' "$PAYLOAD_LIST" | grep -q 'Library/Application Support/HP1020Printer/network-host.conf'
printf '%s\n' "$PAYLOAD_LIST" | grep -q 'Library/LaunchDaemons/com.zwb124.hp1020-printer-app.plist'
echo "$PAYLOAD_LIST" | grep 'HP1020Printer' | sort

file "$ROOT/.build/HP1020-Printer-Application-$HP1020_VERSION-arm64.pkg"
shasum -a 256 "$ROOT/.build/HP1020-Printer-Application-$HP1020_VERSION-arm64.pkg"
