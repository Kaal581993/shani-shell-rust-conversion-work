#!/bin/sh
# nmcli, for the saved-networks test: one Wi-Fi network whose metered, zone and
# autoconnect settings live in /tmp/nm-*; every call is written to /tmp/nm-log.
# A Wi-Fi card that cannot host a hotspot and a VPN that wants its password
# answer as NetworkManager does (dev/shell-parts/switch-failures.sh).
echo "$*" >> /tmp/nm-log
case "$*" in
    "device wifi hotspot "*) echo "Error: Device 'wlan0' does not support AP mode." >&2; exit 10 ;;
    "connection up Work VPN") echo "Error: Connection activation failed: Secrets were required, but not provided." >&2; exit 4 ;;
    "-t -f UUID,TYPE,AUTOCONNECT,NAME connection show") echo "u-home:802-11-wireless:$(cat /tmp/nm-auto 2>/dev/null || echo yes):Home\:Wi-Fi" ;;
    "-g connection.metered connection show u-home") cat /tmp/nm-metered 2>/dev/null || echo no ;;
    "connection modify u-home connection.metered "*) echo "$5" > /tmp/nm-metered ;;
    "connection modify u-home connection.autoconnect "*) echo "$5" > /tmp/nm-auto ;;
    "-g connection.zone connection show u-home") cat /tmp/nm-zone 2>/dev/null || echo ;;
    "connection modify u-home connection.zone"*) printf '%s\n' "$5" > /tmp/nm-zone ;;
esac
exit 0
