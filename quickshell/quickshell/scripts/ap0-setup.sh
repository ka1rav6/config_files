#!/bin/sh
# One-time root setup so the hotspot can run beside the normal Wi-Fi link.
#
#   sudo ~/.config/quickshell/scripts/ap0-setup.sh           install
#   sudo ~/.config/quickshell/scripts/ap0-setup.sh --remove  undo
#
# The Intel BE201 (iwlmld) allows one AP interface next to the station, on the
# SAME channel (`iw list`: #{ managed } <= 2, #{ AP } <= 1, #channels <= 1).
# This creates that second interface, ap0, and makes it permanent:
#
#   /etc/systemd/system/wifi-ap0.service
#       Creates ap0 on wlo1's radio at boot, before NetworkManager starts.
#       Fixed MAC (wlo1's + 2) so NetworkManager sees the same device each boot.
#
#   /etc/NetworkManager/conf.d/90-ap0-hotspot.conf
#       Only the "Hotspot" profile may ever activate on ap0. Without this, NM
#       treats ap0 as a spare Wi-Fi card and autoconnects a saved network on it
#       -- a second client link instead of an access point.
#
# NetworkManager is NOT restarted (that would drop the current connection); its
# config is reloaded in place and the running ap0 is told not to autoconnect.
set -eu

UNIT=/etc/systemd/system/wifi-ap0.service
NMCONF=/etc/NetworkManager/conf.d/90-ap0-hotspot.conf
PARENT=wlo1
AP=ap0
AP_MAC=28:92:00:46:9b:9d

if [ "$(id -u)" -ne 0 ]; then
    echo "Run with sudo." >&2
    exit 1
fi

if [ "${1:-}" = "--remove" ]; then
    systemctl disable --now wifi-ap0.service 2>/dev/null || true
    rm -f "$UNIT" "$NMCONF"
    systemctl daemon-reload
    nmcli general reload conf || true
    [ -e /sys/class/net/$AP ] && iw dev $AP del || true
    echo "Removed $AP setup."
    exit 0
fi

command -v iw >/dev/null || { echo "iw is not installed: sudo apt install iw" >&2; exit 1; }

cat > "$UNIT" <<EOF
[Unit]
Description=Virtual Wi-Fi AP interface $AP on $PARENT (hotspot beside station)
BindsTo=sys-subsystem-net-devices-$PARENT.device
After=sys-subsystem-net-devices-$PARENT.device
Before=NetworkManager.service

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/bin/sh -c '[ -e /sys/class/net/$AP ] || /usr/sbin/iw dev $PARENT interface add $AP type __ap addr $AP_MAC'
ExecStop=/bin/sh -c '[ ! -e /sys/class/net/$AP ] || /usr/sbin/iw dev $AP del'

[Install]
WantedBy=multi-user.target
EOF

# Matched by UUID: NetworkManager 1.46 did not honour the documented
# `id=Hotspot` form and refused the Hotspot profile itself on ap0. Rerun this
# script if the Hotspot profile is ever deleted and recreated.
#
# managed=0: while the hotspot is off, NM and wpa_supplicant leave ap0 alone.
# A managed-but-idle ap0 is scanned by wpa_supplicant, competing with wlo1 for
# the one radio. hotspot.py `up` overrides this at runtime over D-Bus
# (`nmcli device set ap0 managed yes`) and `down` puts it back.
HOTSPOT_UUID=$(nmcli -g connection.uuid connection show Hotspot 2>/dev/null || true)
{
    echo "# Written by ~/.config/quickshell/scripts/ap0-setup.sh"
    echo "# ap0 exists only to host the hotspot; nothing else may connect on it."
    echo "[device-ap0-hotspot-only]"
    echo "match-device=interface-name:$AP"
    echo "managed=0"
    if [ -n "$HOTSPOT_UUID" ]; then
        echo "allowed-connections=uuid:$HOTSPOT_UUID"
    else
        echo "No Hotspot profile yet: ap0 left open to all profiles (autoconnect off)." >&2
    fi
} > "$NMCONF"

systemctl daemon-reload
systemctl enable --now wifi-ap0.service
nmcli general reload conf

# The conf only takes effect for ap0 when NM next sees the device appear; the
# running one is fenced off right now instead.
for _ in 1 2 3 4 5; do
    nmcli -t -f DEVICE device | grep -qx "$AP" && break
    sleep 1
done
nmcli device set "$AP" autoconnect no || true
nmcli device set "$AP" managed no || true

echo "Done. $AP:"
iw dev $AP info | sed -n '1,4p'
