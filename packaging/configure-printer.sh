#!/bin/bash
set -euo pipefail
[ "$#" -ge 1 ]&&[ "$#" -le 2 ]||{ echo "Usage: $0 IP [PORT]";exit 2; }
HOST="$1";PORT="$2";[ -n "$PORT" ]||PORT=9100
case "$PORT" in *[!0-9]*|'') echo "Invalid port";exit 2;;esac
PPD="/Library/Printers/PPDs/Contents/Resources/HP LaserJet 1020 Network.ppd"
[ -x /usr/libexec/cups/backend/hp1020net ]&&[ -f "$PPD" ]||{ echo "Install package first";exit 1; }
/usr/sbin/lpadmin -p HP_LaserJet_1020 -E -v "hp1020net://$HOST:$PORT" -P "$PPD" -o printer-is-shared=false -D "HP LaserJet 1020" -L "Network"
/usr/bin/lpoptions -d HP_LaserJet_1020
