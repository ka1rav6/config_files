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
DISPATCH=/etc/NetworkManager/dispatcher.d/90-hotspot-yield
PARENT=wlo1
AP=ap0
AP_MAC=28:92:00:46:9b:9d

if [ "$(id -u)" -ne 0 ]; then
    echo "Run with sudo." >&2
    exit 1
fi

if [ "${1:-}" = "--remove" ]; then
    systemctl disable --now wifi-ap0.service 2>/dev/null || true
    rm -f "$UNIT" "$NMCONF" "$DISPATCH"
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

# Watchdog. While the hotspot runs on ap0 it holds the radio's only channel,
# so once wlo1 loses its link it cannot join ANY network on another channel
# ("SME: Authentication request to the driver failed") until the hotspot
# stops -- Wi-Fi stays dead until reboot. When wlo1 goes down with the hotspot
# up on ap0, this stops the hotspot, hands ap0 back, and undoes the 2.4 GHz
# pin hotspot.py `up --move-wifi` put on the Wi-Fi profile.
#
# Runs as root, so the user-writable record of that pin is parsed with
# `python3 -I` and only a well-formed UUID and a known band reach nmcli.
USER_HOME=$(getent passwd "${SUDO_USER:-root}" | cut -d: -f6)
MOVED="$USER_HOME/.cache/quickshell/hotspot-moved-wifi.json"
cat > "$DISPATCH" <<'EOF'
#!/bin/sh
# Written by ~/.config/quickshell/scripts/ap0-setup.sh -- see the comment there.
[ "$1" = wlo1 ] && [ "$2" = down ] || exit 0
nmcli -t -f NAME,DEVICE connection show --active | grep -qx 'Hotspot:ap0' || exit 0

logger -t hotspot-yield "wlo1 lost its link; stopping Hotspot on ap0 so Wi-Fi can reconnect"
nmcli connection down Hotspot
nmcli device set ap0 managed no

MOVED='@MOVED@'
[ -f "$MOVED" ] || exit 0
set -- $(python3 -I - "$MOVED" <<'PY'
import json, re, sys
try:
    d = json.load(open(sys.argv[1]))
except Exception:
    sys.exit()
u, b = str(d.get("uuid", "")), d.get("band", "")
if re.fullmatch(r"[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}", u) and b in ("", "a", "bg"):
    print(u, b or "-")
PY
)
if [ $# -eq 2 ]; then
    [ "$2" = - ] && set -- "$1" ""
    nmcli connection modify "$1" 802-11-wireless.band "$2"
fi
rm -f "$MOVED"
EOF
sed -i "s|@MOVED@|$MOVED|" "$DISPATCH"
chown root:root "$DISPATCH"
chmod 0755 "$DISPATCH"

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
