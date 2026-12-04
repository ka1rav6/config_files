#!/usr/bin/env python3
"""Wi-Fi hotspot backend for services/Hotspot.qml, over libnm.

Usage:
  hotspot.py monitor      print a status JSON line now and on every change
  hotspot.py secret       print the saved hotspot password (one line)
  hotspot.py save         read {"ssid","psk","band","hidden"} as ONE JSON line
                          on stdin; create or update the profile
  hotspot.py up IFACE [--move-wifi]
                          start the hotspot on IFACE (see "SHARED RADIO")
  hotspot.py down         stop it and undo what `up` changed (see "IDLE ap0")

Turning the hotspot on and off is plain `nmcli connection up/down` from the
QML side: nmcli waits for activation and its error text is already readable.
This script exists for the two things nmcli cannot do cleanly:

  * SECRETS NEVER GO ON A COMMAND LINE. `nmcli connection modify ... psk X`
    would put the password in /proc/<pid>/cmdline, readable by every user on
    the box. Here it arrives on stdin and goes straight to NetworkManager over
    D-Bus. Same rule as RadarSheet.qml's passphrase box.
  * EVENT-DRIVEN STATUS. `monitor` sits on libnm's signals and prints a line
    only when something relevant changes, so the shell has no polling timer
    for on/off state. The one exception is the client count -- a phone joining
    is not a NetworkManager event -- which is re-read every few seconds, and
    only while the hotspot is actually on.

SHARED RADIO
  On ap0 the hotspot shares wlo1's radio, and the driver allows only ONE
  channel across both (`iw list`: #{ AP } <= 1, #channels <= 1). So `up`
  first pins the profile's band/channel to whatever wlo1 is on right now --
  without that, NM picks its own channel and activation fails. On wlo1 itself
  the channel goes back to automatic. Done with `nmcli connection modify`,
  which touches no secrets.

  The same rule means that WHILE THE HOTSPOT IS ON, wlo1 cannot roam to an
  access point on another channel: the driver refuses ("SME: Authentication
  request to the driver failed"). On a multi-AP network the Wi-Fi link drops
  whenever it needs to roam. Turning the hotspot off frees it again.

IDLE ap0
  When the hotspot is off, ap0 is set unmanaged so wpa_supplicant leaves it
  alone (otherwise it scans on ap0 too, competing with wlo1 on one radio).
  `up` makes it managed again first; `down` releases it. If `up --move-wifi`
  pinned the Wi-Fi profile to 2.4 GHz, the original band is recorded in
  MOVED_FILE and `down` (or a failed `up`) restores it, so the pin never
  outlives the hotspot.

The profile is the NetworkManager connection named "Hotspot". If it does not
exist, `save` creates it (WPA2-PSK, AES, ipv4 shared, autoconnect off).
"""

import json
import os
import socket
import subprocess
import sys
import time

import gi

gi.require_version("NM", "1.0")
from gi.repository import GLib, NM  # noqa: E402

PROFILE = "Hotspot"
CLIENT_POLL_SECONDS = 4
# Kept in ~/.cache, not /run: the band pin is saved in the profile and
# survives a reboot, so the record of what to restore must too.
MOVED_FILE = os.path.join(
    os.environ.get("XDG_CACHE_HOME") or os.path.expanduser("~/.cache"),
    "quickshell", "hotspot-moved-wifi.json")


def find_profile(client):
    for c in client.get_connections():
        if c.get_id() == PROFILE:
            return c
    return None


def find_active(client):
    for ac in client.get_active_connections() or []:
        if ac.get_id() == PROFILE:
            return ac
    return None


def wifi_devices(client):
    return [d for d in client.get_devices() if d.get_device_type() == NM.DeviceType.WIFI]


def ap_interface(client):
    """Interface the hotspot should run on.

    A second virtual Wi-Fi interface (e.g. `ap0`, made with
    `iw dev wlo1 interface add ap0 type __ap`) lets the card keep its normal
    Wi-Fi connection while it hosts the hotspot. When one exists and is not
    joined to anything, prefer it; otherwise fall back to the main radio,
    which means joining the hotspot drops the current Wi-Fi.
    """
    devs = wifi_devices(client)
    for d in devs:
        # Any state, UNMANAGED included: ap0 is kept unmanaged while the
        # hotspot is off (see "IDLE ap0") and `up` hands it back to NM.
        if d.get_iface().startswith("ap"):
            return d.get_iface(), True
    main = [d for d in devs if not d.get_iface().startswith("ap")]
    return (main[0].get_iface() if main else ""), False


def station_channel(client):
    """(band, channel) wlo1 is joined on, or None when it is not joined."""
    for d in wifi_devices(client):
        if d.get_iface().startswith("ap"):
            continue
        ap = d.get_active_access_point()
        if ap is None or d.get_state() != NM.DeviceState.ACTIVATED:
            continue
        freq = ap.get_frequency()
        if not freq:
            continue
        return ("a" if freq > 4900 else "bg"), NM.utils_wifi_freq_to_channel(freq)
    return None


def clients_on(iface):
    """Stations currently on the hotspot, from the kernel neighbour table."""
    if not iface:
        return []
    try:
        out = subprocess.run(
            ["ip", "-j", "-4", "neigh", "show", "dev", iface],
            capture_output=True, text=True, timeout=3,
        ).stdout
        rows = json.loads(out or "[]")
    except Exception:
        return []
    live = {"REACHABLE", "STALE", "DELAY", "PROBE"}
    return [
        {"ip": r.get("dst", ""), "mac": r.get("lladdr", "")}
        for r in rows
        if r.get("lladdr") and live.intersection(r.get("state", []))
    ]


def status(client):
    prof = find_profile(client)
    ac = find_active(client)
    iface, concurrent = ap_interface(client)

    st = {
        "exists": prof is not None,
        "ssid": "",
        "band": "bg",
        "hidden": False,
        "state": "off",          # off | starting | on | stopping
        "iface": iface,
        "concurrent": concurrent,
        "uplink": "",
        "clients": [],
        "stationBand": "",
        "stationChannel": 0,
    }

    sta = station_channel(client)
    if sta is not None:
        st["stationBand"], st["stationChannel"] = sta

    if prof is not None:
        w = prof.get_setting_wireless()
        if w is not None:
            raw = w.get_ssid()
            st["ssid"] = raw.get_data().decode("utf-8", "replace") if raw else ""
            st["band"] = w.get_band() or "bg"
            st["hidden"] = bool(w.get_hidden())

    if ac is not None:
        s = ac.get_state()
        if s == NM.ActiveConnectionState.ACTIVATED:
            st["state"] = "on"
        elif s == NM.ActiveConnectionState.ACTIVATING:
            st["state"] = "starting"
        elif s == NM.ActiveConnectionState.DEACTIVATING:
            st["state"] = "stopping"
        devs = ac.get_devices()
        if devs:
            st["iface"] = devs[0].get_iface()

    # What the hotspot is sharing: the primary connection, if it is not the
    # hotspot itself. Empty means clients get a network with no internet.
    primary = client.get_primary_connection()
    if primary is not None and primary.get_id() != PROFILE:
        st["uplink"] = primary.get_id()

    if st["state"] == "on":
        st["clients"] = clients_on(st["iface"])

    return st


def die_with_parent():
    """Exit when quickshell does, even if it is killed outright.

    The monitor only writes on change, so a broken stdout alone could leave it
    running for hours after the shell is gone.
    """
    try:
        import ctypes
        import signal
        libc = ctypes.CDLL("libc.so.6", use_errno=True)
        libc.prctl(1, signal.SIGTERM)          # PR_SET_PDEATHSIG
    except Exception:
        pass


def cmd_monitor():
    die_with_parent()
    client = NM.Client.new(None)
    loop = GLib.MainLoop()
    pending = {"id": 0}
    last = {"line": None}
    watched = set()

    def emit():
        pending["id"] = 0
        line = json.dumps(status(client), sort_keys=True)
        if line != last["line"]:
            last["line"] = line
            print(line, flush=True)
        return False

    def schedule(*_args):
        # Coalesce bursts: one activation fires a dozen signals.
        if not pending["id"]:
            pending["id"] = GLib.timeout_add(150, emit)

    def watch_object(obj, signal):
        key = (id(obj), signal)
        if key in watched:
            return
        watched.add(key)
        obj.connect(signal, schedule)

    def rewire(*_args):
        for d in client.get_devices():
            watch_object(d, "state-changed")
        for c in client.get_connections():
            if c.get_id() == PROFILE:
                watch_object(c, "changed")
        for ac in client.get_active_connections() or []:
            watch_object(ac, "notify::state")
        schedule()

    for sig in ("notify::active-connections", "notify::primary-connection",
                "connection-added", "connection-removed",
                "device-added", "device-removed"):
        client.connect(sig, rewire)

    def poll_clients():
        if find_active(client) is not None:
            schedule()
        return True

    GLib.timeout_add_seconds(CLIENT_POLL_SECONDS, poll_clients)

    # The shell stops this by killing it; also exit if stdout goes away.
    rewire()
    emit()
    try:
        loop.run()
    except KeyboardInterrupt:
        pass


def cmd_secret():
    client = NM.Client.new(None)
    prof = find_profile(client)
    if prof is None:
        return 0
    try:
        secrets = prof.get_secrets("802-11-wireless-security", None)
        psk = secrets.unpack().get("802-11-wireless-security", {}).get("psk", "")
    except GLib.Error as e:
        print(e.message, file=sys.stderr)
        return 1
    print(psk)
    return 0


def station_connection(client):
    """The RemoteConnection wlo1 is joined with, or None."""
    for d in wifi_devices(client):
        if d.get_iface().startswith("ap"):
            continue
        ac = d.get_active_connection()
        if ac is not None and d.get_state() == NM.DeviceState.ACTIVATED:
            return d.get_iface(), ac.get_connection()
    return None, None


def cmd_up(iface, move_wifi=False):
    """Start the hotspot on IFACE.

    THIS CARD CAN ONLY HOST ON 2.4 GHz. Its firmware-managed regulatory domain
    (country IN) flags every 5 GHz channel "No IR": it may join a 5 GHz
    network but never beacon on one. The IR-CONCURRENT relaxation on some of
    those channels applies to P2P-GO, not AP, so `iw` shows it and the kernel
    still refuses ("Failed to set beacon parameters").

    On ap0 the AP must also share wlo1's channel. So when wlo1 is on 5 GHz,
    the hotspot cannot start beside it -- this fails in a second with that
    reason instead of NetworkManager's 25 s "took too long". With --move-wifi,
    the current Wi-Fi profile is pinned to 2.4 GHz and rejoined first (a few
    seconds' drop), then the hotspot starts on that channel.
    """
    client = NM.Client.new(None)
    if find_profile(client) is None:
        print("No Hotspot profile yet.", file=sys.stderr)
        return 1

    rc = _up(client, iface, move_wifi)
    if rc != 0:
        cleanup()
    return rc


def _up(client, iface, move_wifi):
    channel = 0
    if iface.startswith("ap") and station_channel(client) is None:
        # Wi-Fi not joined: an AP on ap0 would hold a channel of its own and
        # then wlo1 could not join any network on another one. Host on the
        # idle main radio instead.
        main = [d for d in wifi_devices(client) if not d.get_iface().startswith("ap")]
        if main:
            iface = main[0].get_iface()
    if iface.startswith("ap"):
        sta = station_channel(client)
        if sta is not None and sta[0] == "a":
            sta_iface, sta_conn = station_connection(client)
            if not move_wifi or sta_conn is None:
                print("WIFI_ON_5GHZ: Wi-Fi is on 5 GHz; this card can only host a hotspot on 2.4 GHz.",
                      file=sys.stderr)
                return 3
            w = sta_conn.get_setting_wireless()
            remember_move(sta_conn.get_uuid(), (w.get_band() if w else None) or "")
            mod = nmcli("connection", "modify", sta_conn.get_uuid(), "802-11-wireless.band", "bg")
            if mod.returncode != 0:
                return mod.returncode
            rejoin = nmcli("connection", "up", sta_conn.get_uuid(), "ifname", sta_iface)
            if rejoin.returncode != 0:
                return rejoin.returncode
            sta = station_channel(NM.Client.new(None))
        if sta is not None:
            channel = sta[1]

        if not set_managed(iface, True):
            print(f"Could not hand {iface} to NetworkManager.", file=sys.stderr)
            return 1

    mod = nmcli("connection", "modify", PROFILE,
                "802-11-wireless.band", "bg", "802-11-wireless.channel", str(channel))
    if mod.returncode != 0:
        return mod.returncode

    return nmcli("connection", "up", PROFILE, "ifname", iface).returncode


def cmd_down():
    """Stop the hotspot, then release ap0 and restore a moved Wi-Fi band."""
    client = NM.Client.new(None)
    rc = 0
    if find_active(client) is not None:
        rc = nmcli("connection", "down", PROFILE).returncode
    cleanup()
    return rc


def nmcli(*args):
    """Run nmcli; pass its stderr through so the shell can show it."""
    r = subprocess.run(["nmcli", *args], capture_output=True, text=True)
    if r.returncode != 0:
        sys.stderr.write(r.stderr)
    return r


def set_managed(iface, on):
    """Hand IFACE to (or take it from) NetworkManager; wait until it settles."""
    if nmcli("device", "set", iface, "managed", "yes" if on else "no").returncode != 0:
        return False
    if not on:
        return True
    # A newly managed device passes through UNAVAILABLE before it can take a
    # connection; `connection up` too early fails with "not available".
    for _ in range(30):
        for d in wifi_devices(NM.Client.new(None)):
            if d.get_iface() == iface and d.get_state() >= NM.DeviceState.DISCONNECTED:
                return True
        time.sleep(0.2)
    return False


def remember_move(uuid, band):
    # Keep the FIRST recorded band: a second `up --move-wifi` before `down`
    # would otherwise record "bg" as the original.
    if os.path.exists(MOVED_FILE):
        return
    os.makedirs(os.path.dirname(MOVED_FILE), exist_ok=True)
    with open(MOVED_FILE, "w") as f:
        json.dump({"uuid": uuid, "band": band}, f)


def cleanup():
    """Undo `up`'s side effects. Safe to call when there are none."""
    client = NM.Client.new(None)
    for d in wifi_devices(client):
        if d.get_iface().startswith("ap") and d.get_state() != NM.DeviceState.UNMANAGED:
            set_managed(d.get_iface(), False)
    try:
        with open(MOVED_FILE) as f:
            moved = json.load(f)
    except (OSError, ValueError):
        return
    # Saved profile only: the live link stays where it is (no drop); the next
    # join or roam may use 5 GHz again.
    # The record goes either way: a profile deleted since would otherwise
    # leave it behind and block remember_move() forever.
    nmcli("connection", "modify", moved["uuid"], "802-11-wireless.band", moved.get("band", ""))
    os.remove(MOVED_FILE)


def valid_psk(psk):
    if len(psk) == 64:
        return all(c in "0123456789abcdefABCDEF" for c in psk)
    return 8 <= len(psk) <= 63 and all(32 <= ord(c) <= 126 for c in psk)


def cmd_save():
    try:
        req = json.loads(sys.stdin.readline())
    except Exception:
        print("Bad request.", file=sys.stderr)
        return 1

    ssid = str(req.get("ssid", "")).strip()
    psk = str(req.get("psk", ""))
    band = req.get("band", "bg")
    hidden = bool(req.get("hidden", False))

    if not ssid or len(ssid.encode()) > 32:
        print("Name must be 1-32 characters.", file=sys.stderr)
        return 1
    if not valid_psk(psk):
        print("Password must be 8-63 characters.", file=sys.stderr)
        return 1
    # 2.4 GHz only: see cmd_up for why this card cannot host on 5 GHz.
    band = "bg"

    client = NM.Client.new(None)
    prof = find_profile(client)
    creating = prof is None

    conn = NM.SimpleConnection.new() if creating else NM.SimpleConnection.new_clone(prof)

    s_con = conn.get_setting_connection()
    if s_con is None:
        s_con = NM.SettingConnection.new()
        conn.add_setting(s_con)
    if creating:
        s_con.set_property(NM.SETTING_CONNECTION_ID, PROFILE)
        s_con.set_property(NM.SETTING_CONNECTION_UUID, NM.utils_uuid_generate())
        s_con.set_property(NM.SETTING_CONNECTION_TYPE, "802-11-wireless")
        s_con.set_property(NM.SETTING_CONNECTION_AUTOCONNECT, False)
    # Not pinned to one interface: the shell picks wlo1 or a virtual ap0 at
    # activation time with `nmcli connection up Hotspot ifname <iface>`.
    s_con.set_property(NM.SETTING_CONNECTION_INTERFACE_NAME, None)

    s_wifi = conn.get_setting_wireless()
    if s_wifi is None:
        s_wifi = NM.SettingWireless.new()
        conn.add_setting(s_wifi)
    s_wifi.set_property(NM.SETTING_WIRELESS_SSID, GLib.Bytes.new(ssid.encode()))
    s_wifi.set_property(NM.SETTING_WIRELESS_MODE, NM.SETTING_WIRELESS_MODE_AP)
    s_wifi.set_property(NM.SETTING_WIRELESS_BAND, band)
    s_wifi.set_property(NM.SETTING_WIRELESS_CHANNEL, 0)
    s_wifi.set_property(NM.SETTING_WIRELESS_HIDDEN, hidden)

    s_sec = conn.get_setting_wireless_security()
    if s_sec is None:
        s_sec = NM.SettingWirelessSecurity.new()
        conn.add_setting(s_sec)
    s_sec.set_property(NM.SETTING_WIRELESS_SECURITY_KEY_MGMT, "wpa-psk")
    s_sec.set_property(NM.SETTING_WIRELESS_SECURITY_PSK, psk)
    s_sec.set_property(NM.SETTING_WIRELESS_SECURITY_PSK_FLAGS, NM.SettingSecretFlags.NONE)
    if creating:
        s_sec.set_property(NM.SETTING_WIRELESS_SECURITY_PROTO, ["rsn"])
        s_sec.set_property(NM.SETTING_WIRELESS_SECURITY_PAIRWISE, ["ccmp"])
        s_sec.set_property(NM.SETTING_WIRELESS_SECURITY_GROUP, ["ccmp"])

    s_ip4 = conn.get_setting_ip4_config()
    if s_ip4 is None:
        s_ip4 = NM.SettingIP4Config.new()
        conn.add_setting(s_ip4)
    s_ip4.set_property(NM.SETTING_IP_CONFIG_METHOD, NM.SETTING_IP4_CONFIG_METHOD_SHARED)

    if conn.get_setting_ip6_config() is None:
        s_ip6 = NM.SettingIP6Config.new()
        s_ip6.set_property(NM.SETTING_IP_CONFIG_METHOD, NM.SETTING_IP6_CONFIG_METHOD_IGNORE)
        conn.add_setting(s_ip6)

    try:
        conn.verify()
    except GLib.Error as e:
        print(e.message, file=sys.stderr)
        return 1

    # libnm's add/update are async-only; run a loop just long enough for the
    # reply so a refusal (polkit, bad setting) surfaces as a real error.
    loop = GLib.MainLoop()
    result = {"err": None}

    def done(source, res, _data):
        try:
            if creating:
                client.add_connection2_finish(res)
            else:
                prof.update2_finish(res)
        except GLib.Error as e:
            result["err"] = e.message
        loop.quit()

    settings = conn.to_dbus(NM.ConnectionSerializationFlags.ALL)
    if creating:
        client.add_connection2(settings, NM.SettingsAddConnection2Flags.TO_DISK,
                               None, True, None, done, None)
    else:
        prof.update2(settings, NM.SettingsUpdate2Flags.TO_DISK,
                     None, None, done, None)
    loop.run()

    if result["err"]:
        print(result["err"], file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv) > 1 else ""
    if cmd == "monitor":
        cmd_monitor()
    elif cmd == "secret":
        sys.exit(cmd_secret())
    elif cmd == "save":
        sys.exit(cmd_save())
    elif cmd == "up" and len(sys.argv) > 2:
        sys.exit(cmd_up(sys.argv[2], "--move-wifi" in sys.argv[3:]))
    elif cmd == "down":
        sys.exit(cmd_down())
    else:
        print(__doc__, file=sys.stderr)
        sys.exit(2)
