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
if [[ -z "${HP1020_VERSION:-}" ]]; then
  HP1020_VERSION="$(tr -d '[:space:]' < "$ROOT/VERSION")"
fi
[[ "$HP1020_VERSION" =~ ^[0-9]+\\.[0-9]+\\.[0-9]+$ ]]
CARGO_VERSION="$(sed -n 's/^version="\\([^"]*\\)"/\\1/p' "$ROOT/Cargo.toml" | head -n 1)"
[[ "$CARGO_VERSION" == "$HP1020_VERSION" ]] || { echo "Version mismatch: Cargo.toml=$CARGO_VERSION, package=$HP1020_VERSION" >&2; exit 2; }

if [[ ! -x "$ROOT/.build/bin/hp1020-printer-app" ]]; then
  echo "Missing compiled Printer Application binary." >&2
  exit 2
fi
rm -rf "$PKGROOT"
mkdir -p "$BIN" "$LIB" "$APPROOT/firmware" "$APPROOT" "$PKGROOT/Library/LaunchDaemons"
cat > "$BIN/configure-network-printer" <<'CONFIG'
#!/bin/bash
set -euo pipefail
if [[ "$#" -ne 2 ]]; then
  echo "Usage: configure-network-printer HOST PORT" >&2
  exit 2
fi
HOST="$1"
PORT="$2"
[[ "$HOST" =~ ^[A-Za-z0-9.-]{1,253}$ ]] || { echo "Invalid IPv4 address or hostname." >&2; exit 2; }
[[ "$PORT" =~ ^[0-9]{1,5}$ ]] || { echo "Invalid TCP port." >&2; exit 2; }
PORT=$((10#$PORT))
(( PORT >= 1 && PORT <= 65535 )) || { echo "Invalid TCP port." >&2; exit 2; }
CONFIG_DIR="/Library/Application Support/HP1020Printer"
CONFIG_FILE="$CONFIG_DIR/network-host.conf"
LABEL="com.zwb124.hp1020-printer-app"
PLIST="/Library/LaunchDaemons/$LABEL.plist"
QUEUE="HP1020_Printer"
IPP_URI="ipp://127.0.0.1:8631/ipp/print"
/usr/bin/install -d -o root -g wheel -m 0755 "$CONFIG_DIR"
TMP_FILE="$(/usr/bin/mktemp "$CONFIG_DIR/.network-host.XXXXXX")"
trap '/bin/rm -f "$TMP_FILE"' EXIT
printf '%s:%s\n' "$HOST" "$PORT" > "$TMP_FILE"
/usr/sbin/chown root:wheel "$TMP_FILE"
/bin/chmod 0600 "$TMP_FILE"
/bin/mv -f "$TMP_FILE" "$CONFIG_FILE"
/usr/bin/touch "$CONFIG_DIR/config-v1"
/bin/launchctl print "system/$LABEL" >/dev/null 2>&1 || /bin/launchctl enable "system/$LABEL"
/bin/launchctl bootstrap system "$PLIST"
/bin/launchctl kickstart -k "system/$LABEL"
ADDED=0
for _ in $(/usr/bin/seq 1 45); do
  if /usr/sbin/lpadmin -p "$QUEUE" -E -v "$IPP_URI" -m everywhere -D "HP LaserJet 1020 Plus" -o printer-is-shared=false >/dev/null 2>&1; then
    ADDED=1
    break
  fi
  /bin/sleep 1
done
if [[ "$ADDED" -ne 1 ]]; then
  echo "The local IPP printer did not become available. Check launchd and /var/log/hp1020-printer-app.log." >&2
  exit 1
fi
/usr/sbin/lpadmin -p "$QUEUE" -E
echo "HP LaserJet 1020 Plus added. Target: $HOST:$PORT"
echo "The macOS queue uses the local IPP service; change the target later in HP1020 Printer Utility."
CONFIG
chmod 0755 "$BIN/configure-network-printer"
bash -n "$BIN/configure-network-printer"

cat > "$BIN/initialize-printer" <<'INITIALIZE'
#!/bin/bash
set -euo pipefail
SOCKET="/Library/Application Support/HP1020Printer/control.sock"
for _ in $(/usr/bin/seq 1 10); do [[ -S "$SOCKET" ]] && break; /bin/sleep 1; done
if [[ ! -S "$SOCKET" ]]; then echo "HP1020 后台服务未运行，或控制接口尚未就绪。" >&2; exit 1; fi
RESPONSE="$(printf 'INITIALIZE\n' | /usr/bin/nc -U -w 30 "$SOCKET" 2>&1)" || { echo "$RESPONSE" >&2; exit 1; }
case "$RESPONSE" in
  OK:*) echo "打印机固件已重新初始化。" ;;
  *) echo "$RESPONSE" >&2; exit 1 ;;
esac
INITIALIZE
chmod 0755 "$BIN/initialize-printer"
bash -n "$BIN/initialize-printer"

# Finder-launchable uninstaller. The user chooses whether to preserve
# the protected network target and PAPPL state before authorizing removal.
cat > "$APPROOT/uninstall.command" <<'UNINSTALL_COMMAND'
#!/bin/bash
set -euo pipefail

LABEL="com.zwb124.hp1020-printer-app"
CONFIG_DIR="/Library/Application Support/HP1020Printer"

if [[ "${1:-}" == "--root" ]]; then
  MODE="${2:-}"
else
  echo "HP1020 Printer Application 卸载程序"
  echo
  echo "1) 彻底卸载：删除程序、后台服务、打印队列、网络配置和运行状态"
  echo "2) 卸载程序但保留网络配置与运行状态"
  echo
  read -r -p "请选择 [1/2]（直接回车取消）: " MODE
fi

case "$MODE" in
  1|2) ;;
  *) echo "已取消卸载。"; exit 0 ;;
esac

if [[ "$(/usr/bin/id -u)" -ne 0 ]]; then
  /usr/bin/osascript - "$0" "$MODE" <<'APPLESCRIPT'
on run argv
  set scriptPath to item 1 of argv
  set uninstallMode to item 2 of argv
  set commandText to "/bin/bash " & quoted form of scriptPath & " --root " & quoted form of uninstallMode
  set resultText to do shell script commandText with administrator privileges
  display dialog resultText buttons {"完成"} default button "完成" with title "HP1020 卸载结果"
end run
APPLESCRIPT
  exit $?
fi

echo "正在停止 HP1020 后台服务..."
for label in \
  "$LABEL" \
  com.zwb124.hp1020-printer-app-0.4.1 \
  com.zwb124.hp1020-printer-app-0.4.2; do
  /bin/launchctl bootout "system/$label" >/dev/null 2>&1 || true
done

echo "正在删除 HP1020 打印队列..."
for queue in HP1020_Printer HP1020_Printer_Application HP_LaserJet_1020; do
  /usr/sbin/lpadmin -x "$queue" >/dev/null 2>&1 || true
done

echo "正在删除后台服务定义和应用程序..."
for plist in \
  /Library/LaunchDaemons/com.zwb124.hp1020-printer-app.plist \
  /Library/LaunchDaemons/com.zwb124.hp1020-printer-app-0.4.1.plist \
  /Library/LaunchDaemons/com.zwb124.hp1020-printer-app-0.4.2.plist; do
  /bin/rm -f "$plist"
done
/bin/rm -rf "/Applications/HP1020 Printer Utility.app"

for path in \
  /Library/Printers/HP1020Printer \
  /Library/Printers/HP1020Printer-0.4.1 \
  /Library/Printers/HP1020Printer-0.4.2 \
  /Library/Printers/hp1020 \
  "/Library/Printers/PPDs/Contents/Resources/HP LaserJet 1020 Network.ppd"; do
  /bin/rm -rf "$path"
done
/bin/rm -f /usr/libexec/cups/filter/rastertozjs /usr/libexec/cups/backend/hp1020net

if [[ "$MODE" == "1" ]]; then
  /bin/rm -rf "$CONFIG_DIR" \
    "/Library/Application Support/HP1020Printer-0.4.1" \
    "/Library/Application Support/HP1020Printer-0.4.2" \
    "/Library/Caches/com.zwb124.hp1020-printer-app" \
    "/Library/Preferences/com.zwb124.hp1020-printer-app"
else
  echo "已保留网络配置和运行状态：$CONFIG_DIR"
fi

/bin/rm -f /var/log/hp1020-printer-app*.log
/usr/sbin/launchctl kickstart -k system/org.cups.cupsd >/dev/null 2>&1 || true

while IFS= read -r receipt; do
  /usr/sbin/pkgutil --forget "$receipt" >/dev/null 2>&1 || true
done < <(/usr/sbin/pkgutil --pkgs | /usr/bin/grep -i hp1020 || true)

if [[ "$MODE" == "1" ]]; then
  echo "HP1020 已彻底卸载，程序文件、服务、打印队列及配置均已清理。"
else
  echo "HP1020 程序已卸载；网络配置和运行状态已保留。"
fi
UNINSTALL_COMMAND
chmod 0755 "$APPROOT/uninstall.command"
bash -n "$APPROOT/uninstall.command"
mkdir -p "$PKGROOT/Library/Application Support/HP1020Printer"
# No printer address is embedded in the installer.
install -m 0755 "$ROOT/.build/bin/hp1020-printer-app" "$BIN/hp1020-printer-app"

UTILITY="$ROOT/.build/HP1020 Printer Utility.app"
[[ -x "$UTILITY/Contents/MacOS/HP1020PrinterUtility" ]] || { echo "Missing built setup utility." >&2; exit 2; }
mkdir -p "$PKGROOT/Applications"
ditto "$UTILITY" "$PKGROOT/Applications/HP1020 Printer Utility.app"
codesign --verify --deep --strict "$PKGROOT/Applications/HP1020 Printer Utility.app"
! grep -R "10.164.16.91" "$PKGROOT"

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
ACL="$APPROOT/firmware/hp1020.acl"
LABEL="com.zwb124.hp1020-printer-app"
PLIST="/Library/LaunchDaemons/$LABEL.plist"
IPP_PORT=8631
if [ ! -s "$ACL" ] || [ ! -s "$APPROOT/lib/libpappl.1.dylib" ]; then
  echo "ERROR: HP1020 runtime payload is incomplete." >&2
  exit 1
fi
chown -R root:wheel "$APPROOT"
chmod 0755 "$APPROOT/bin/hp1020-printer-app"
/usr/bin/install -d -o root -g wheel -m 0755 "/Library/Application Support/HP1020Printer"
/usr/bin/touch /var/log/hp1020-printer-app.log
/usr/sbin/chown root:wheel /var/log/hp1020-printer-app.log
/bin/chmod 0644 /var/log/hp1020-printer-app.log
/usr/bin/codesign --verify --deep --strict "$APPROOT/bin/hp1020-printer-app"
for dylib in "$APPROOT"/lib/*.dylib; do
  [ -f "$dylib" ] || continue
  /usr/bin/codesign --verify --strict "$dylib"
done
/bin/launchctl enable "system/$LABEL"
/bin/launchctl bootstrap system "$PLIST"
/bin/launchctl kickstart -k "system/$LABEL"
READY=0
for _ in $(/usr/bin/seq 1 60); do
  if /usr/bin/nc -z -w 1 127.0.0.1 "$IPP_PORT" >/dev/null 2>&1; then READY=1; break; fi
  /bin/sleep 1
done
if [ "$READY" -ne 1 ]; then
  echo "ERROR: HP1020 Printer Application did not open 127.0.0.1:$IPP_PORT." >&2
  /bin/launchctl print "system/$LABEL" >&2 || true
  /usr/bin/tail -100 /var/log/hp1020-printer-app.log >&2 || true
  exit 1
fi
echo "HP1020 Printer Application installed. No physical printer address or queue has been configured."
echo "Open /Applications/HP1020 Printer Utility.app to test and add the printer."
exit 0
POST
chmod 0755 "$SCRIPTS/postinstall"

cat > "$SCRIPTS/preinstall" <<'PRE'
#!/bin/bash
set -euo pipefail
CONFIG_DIR="/Library/Application Support/HP1020Printer"
PLIST="/Library/LaunchDaemons/com.zwb124.hp1020-printer-app.plist"
if [ -f "$CONFIG_DIR/config-v1" ]; then
  # Normal upgrade: preserve the user's target, PAPPL state, and CUPS queue.
  /bin/launchctl bootout system "$PLIST" >/dev/null 2>&1 || true
else
  # One-time migration from older builds whose installer embedded a default IP.
  SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
  /bin/bash "$SCRIPT_DIR/uninstall-all.sh"
fi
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
/bin/rm -f /usr/libexec/cups/filter/rastertozjs || true
/bin/rm -f /usr/libexec/cups/backend/hp1020net || true

# Remove old runtime logs; postinstall creates fresh logs for 0.4.2.
/bin/rm -f /var/log/hp1020-printer-app.log /var/log/hp1020-printer-app-install.log
/bin/rm -f /var/log/hp1020-printer-app-0.4.1.log /var/log/hp1020-printer-app-0.4.1-install.log
/bin/rm -f /var/log/hp1020-printer-app-0.4.2.log /var/log/hp1020-printer-app-0.4.2-install.log

# Forget receipts only; this does not remove files by itself.
while IFS= read -r receipt; do
  /usr/sbin/pkgutil --forget "$receipt" >/dev/null 2>&1 || true
done < <(/usr/sbin/pkgutil --pkgs | /usr/bin/grep -i hp1020 || true)

echo "Previous HP1020 application, legacy CUPS files, queues, services and logs removed."
UNINSTALL
chmod 0755 "$SCRIPTS/uninstall-all.sh"
bash -n "$SCRIPTS/preinstall" "$SCRIPTS/uninstall-all.sh"
test -x "$SCRIPTS/postinstall"
test -x "$SCRIPTS/preinstall"
test -x "$SCRIPTS/uninstall-all.sh"
bash -n "$SCRIPTS/postinstall" "$SCRIPTS/preinstall" "$SCRIPTS/uninstall-all.sh"
bash -n "$APPROOT/uninstall.command"
test -x "$APPROOT/uninstall.command"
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
printf '%s\n' "$PAYLOAD_LIST" | grep -q 'Library/Printers/HP1020Printer/bin/initialize-printer'
printf '%s\\n' "$PAYLOAD_LIST" | grep -q 'Library/Printers/HP1020Printer/uninstall.command'
printf '%s\n' "$PAYLOAD_LIST" | grep -q 'Applications/HP1020 Printer Utility.app/Contents/MacOS/HP1020PrinterUtility'
! printf '%s\n' "$PAYLOAD_LIST" | grep -q 'network-host.conf'
printf '%s\n' "$PAYLOAD_LIST" | grep -q 'Library/LaunchDaemons/com.zwb124.hp1020-printer-app.plist'
echo "$PAYLOAD_LIST" | grep 'HP1020Printer' | sort

file "$ROOT/.build/HP1020-Printer-Application-$HP1020_VERSION-arm64.pkg"
shasum -a 256 "$ROOT/.build/HP1020-Printer-Application-$HP1020_VERSION-arm64.pkg"
