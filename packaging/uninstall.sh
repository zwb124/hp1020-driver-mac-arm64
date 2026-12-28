#!/bin/bash
set -euo pipefail
/usr/sbin/lpadmin -x HP_LaserJet_1020 2>/dev/null||true
rm -f /usr/libexec/cups/filter/rastertozjs /usr/libexec/cups/backend/hp1020net
rm -f "/Library/Printers/PPDs/Contents/Resources/HP LaserJet 1020 Network.ppd"
rm -rf /Library/Printers/hp1020
