#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"

[[ "$(uname -s)" == Darwin && "$(uname -m)" == arm64 ]] || { echo "Installer packaging requires native Apple Silicon macOS." >&2; exit 2; }
PKGROOT="$ROOT/.build/pkgroot"
APPROOT="$PKGROOT/Library/Printers/HP1020Printer"
BIN="$APPROOT/bin"
LIB="$APPROOT/lib"
SCRIPTS="$ROOT/packaging/pkg-scripts"

: "${HP1020_HOST:=10.164.16.91}"
: "${HP1020_RAW_PORT:=9100}"
: "${HP1020_IPP_PORT:=8631}"
: "${HP1020_VERSION:=0.3.3}"

if [[ ! -x "$ROOT/.build/bin/hp1020-printer-app" ]]; then
  echo "Missing compiled Printer Application binary." >&2
  exit 2
fi
rm -rf "$PKGROOT"
mkdir -p "$BIN" "$LIB" "$APPROOT/firmware" "$APPROOT" "$PKGROOT/Library/LaunchDaemons"
install -m 0755 "$ROOT/.build/bin/hp1020-printer-app" "$BIN/hp1020-printer-app"

PAPPL_LIB="$(find "$ROOT/.build/pappl-1.4.10/stage/lib" -maxdepth 1 -name 'libpappl*.dylib' -print -quit)"
if [[ -z "$PAPPL_LIB" ]]; then echo "Missing staged PAPPL shared library." >&2; exit 2; fi

# Match the exact ABI install-name expected by the already-linked executable.
# The build output filename can differ (libpappl.dylib vs libpappl.1.dylib).
PAPPL_RUNTIME_DEP="$(otool -L "$BIN/hp1020-printer-app" | awk '/libpappl/ { print $1; exit }')"
PAPPL_RUNTIME_NAME="${PAPPL_RUNTIME_DEP##*/}"
if [[ -z "$PAPPL_RUNTIME_NAME" ]]; then
  echo "Could not determine the PAPPL runtime dependency from hp1020-printer-app." >&2
  otool -L "$BIN/hp1020-printer-app" >&2
  exit 2
fi
cp -L "$PAPPL_LIB" "$LIB/$PAPPL_RUNTIME_NAME"
install_name_tool -id "@rpath/$PAPPL_RUNTIME_NAME" "$LIB/$PAPPL_RUNTIME_NAME"
install_name_tool -add_rpath "@loader_path" "$LIB/$PAPPL_RUNTIME_NAME" 2>/dev/null || true

OPENSSL_PREFIX="$(brew --prefix openssl@3)"
for dylib in "$OPENSSL_PREFIX"/lib/libssl*.dylib "$OPENSSL_PREFIX"/lib/libcrypto*.dylib; do
  [[ -f "$dylib" ]] || continue
  cp -L "$dylib" "$LIB/"
done

# Rewrite non-system dependencies so the app is relocatable inside the package.
for dylib in "$LIB"/*.dylib; do
  while IFS= read -r dep; do
    case "$dep" in
      "$OPENSSL_PREFIX"/lib/*)
        base="$(basename "$dep")"
        install_name_tool -change "$dep" "@loader_path/$base" "$dylib" || true
        ;;
    esac
  done < <(otool -L "$dylib" | tail -n +2 | sed 's/^[[:space:]]*//' | awk '{print $1}')
done
while IFS= read -r dep; do
  case "$dep" in
    "$ROOT"/.build/pappl-1.4.10/stage/lib/*)
      install_name_tool -change "$dep" "@rpath/$(basename "$dep")" "$BIN/hp1020-printer-app" || true
      ;;
  esac
done < <(otool -L "$BIN/hp1020-printer-app" | tail -n +2 | sed 's/^[[:space:]]*//' | awk '{print $1}')
install_name_tool -add_rpath "@executable_path/../lib" "$BIN/hp1020-printer-app"

APP_PAPPL_DEP="$(otool -L "$BIN/hp1020-printer-app" | awk '/libpappl/ { print $1; exit }')"
if [[ "$APP_PAPPL_DEP" != "@rpath/$PAPPL_RUNTIME_NAME" || ! -f "$LIB/$PAPPL_RUNTIME_NAME" ]]; then
  echo "PAPPL runtime dependency is not correctly staged: $APP_PAPPL_DEP" >&2
  ls -la "$LIB" >&2
  otool -L "$BIN/hp1020-printer-app" >&2
  exit 2
fi

cat > "$PKGROOT/Library/LaunchDaemons/com.zwb124.hp1020-printer-app.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>com.zwb124.hp1020-printer-app</string>
  <key>ProgramArguments</key>
  <array>
    <string>/Library/Printers/HP1020Printer/bin/hp1020-printer-app</string>
    <string>--host</string><string>$HP1020_HOST</string>
    <string>--port</string><string>$HP1020_RAW_PORT</string>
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
set -e
ACL_DST="/Library/Printers/HP1020Printer/firmware/hp1020.acl"
LABEL="com.zwb124.hp1020-printer-app"
PLIST="/Library/LaunchDaemons/com.zwb124.hp1020-printer-app.plist"
QUEUE="HP1020_Printer_Application"

# Prefer the Apple bundle when present; otherwise reuse the ACL already
# installed by the working legacy HP1020 driver. Never remove or modify it.
ACL_SRC=""
for candidate in \
  "/Library/Printers/hp/laserjet/hplaserjetzjs.bundle/Contents/Resources/hp1020.acl" \
  "/Library/Printers/hp1020/firmware/hp1020.acl"; do
  if [ -r "$candidate" ]; then
    ACL_SRC="$candidate"
    break
  fi
done

if [ -z "$ACL_SRC" ]; then
  echo "Apple HP 1020 ACL firmware was not found." >&2
  echo "Checked the Apple driver bundle and /Library/Printers/hp1020/firmware/hp1020.acl." >&2
  exit 1
fi
echo "Using HP 1020 ACL firmware from: $ACL_SRC"
install -d -o root -g wheel -m 0755 "$(dirname "$ACL_DST")"
install -o root -g wheel -m 0644 "$ACL_SRC" "$ACL_DST"
chown -R root:wheel /Library/Printers/HP1020Printer
chmod 0755 /Library/Printers/HP1020Printer/bin/hp1020-printer-app

launchctl bootout system "$PLIST" >/dev/null 2>&1 || true
launchctl bootstrap system "$PLIST"
launchctl kickstart -k "system/$LABEL"

# Wait for PAPPL to bind its IPP socket before asking CUPS to create
# the driverless queue. launchctl kickstart is asynchronous.
IPP_PORT=8631
LPADMIN_LOG="/var/log/hp1020-printer-app-install.log"
: > "$LPADMIN_LOG"
READY=0
i=0
while [ "$i" -lt 60 ]; do
  if /usr/bin/nc -z -w 1 127.0.0.1 "$IPP_PORT" >/dev/null 2>&1; then
    READY=1
    break
  fi
  # Stop waiting early if launchd reports that the service has exited.
  if ! launchctl print "system/$LABEL" >/dev/null 2>&1; then
    break
  fi
  i=$((i + 1))
  sleep 1
done

if [ "$READY" -ne 1 ]; then
  echo "ERROR: HP1020 Printer Application did not open 127.0.0.1:$IPP_PORT." >&2
  launchctl print "system/$LABEL" >&2 || true
  /usr/bin/tail -80 /var/log/hp1020-printer-app.log >&2 || true
  exit 1
fi

# Add a separate driverless queue; never remove or modify the legacy queue.
i=0
while [ "$i" -lt 10 ]; do
  if /usr/sbin/lpadmin -p "$QUEUE" -E -v "ipp://127.0.0.1:$IPP_PORT/ipp/print" -m everywhere -D "HP LaserJet 1020 Plus (Printer Application)" >>"$LPADMIN_LOG" 2>&1; then
    /usr/sbin/cupsenable "$QUEUE"
    /usr/sbin/accept "$QUEUE"
    exit 0
  fi
  i=$((i + 1))
  sleep 2
done

echo "ERROR: IPP service is reachable, but CUPS could not create queue $QUEUE." >&2
cat "$LPADMIN_LOG" >&2
launchctl print "system/$LABEL" >&2 || true
/usr/bin/tail -80 /var/log/hp1020-printer-app.log >&2 || true
exit 1
POST
chmod 0755 "$SCRIPTS/postinstall"

cat > "$SCRIPTS/preinstall" <<'PRE'
#!/bin/bash
set -e
# Keep the existing legacy PPD/filter/backend queue intact.
exit 0
PRE
chmod 0755 "$SCRIPTS/preinstall"

mkdir -p "$ROOT/.build"
pkgbuild --root "$PKGROOT" --scripts "$SCRIPTS" \
  --identifier com.zwb124.hp1020-printer-app \
  --version "$HP1020_VERSION" \
  --install-location / \
  "$ROOT/.build/HP1020-Printer-Application-$HP1020_VERSION-arm64.pkg"

file "$ROOT/.build/HP1020-Printer-Application-$HP1020_VERSION-arm64.pkg"
shasum -a 256 "$ROOT/.build/HP1020-Printer-Application-$HP1020_VERSION-arm64.pkg"
