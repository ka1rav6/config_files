pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs

// =============================================================================
// Hotspot — share this machine's connection over Wi-Fi.
// =============================================================================
// Backed by the NetworkManager profile named "Hotspot" (ap mode, ipv4 shared),
// driven through scripts/hotspot.py. See that file's header for why there is a
// helper at all: the password must never go on a command line, and on/off
// state should arrive as events rather than from a polling timer.
//
// ON DEMAND, LIKE SCANNING
//   The monitor process only runs while something wants hotspot state --
//   wantStatus()/dropStatus(), the same named-demand pattern as
//   Network.wantScan(). Closed panels cost nothing.
//
// ONE RADIO, TWO JOBS
//   This laptop's Intel BE201 is a single Wi-Fi interface (wlo1). Running the
//   hotspot on it switches the card from client to access point, so the
//   current Wi-Fi connection drops and the hotspot has no internet to share
//   unless something else (Ethernet, USB/Bluetooth tethering) is the uplink.
//   The card CAN do both at once through a second virtual interface (ap0); if
//   one exists, hotspot.py picks it automatically and `concurrent` is true.
//   The Settings page says which situation you are in before you switch on.
// =============================================================================

Singleton {
    id: root

    readonly property string script: Quickshell.shellDir + "/scripts/hotspot.py"

    // --- State (from `hotspot.py monitor`) -----------------------------------
    property bool known: false            // first status line has arrived
    property bool exists: false           // the "Hotspot" profile exists
    property string ssid: ""
    property string band: "bg"            // "bg" = 2.4 GHz, "a" = 5 GHz
    property bool hidden: false
    property string state: "off"          // off | starting | on | stopping
    property string iface: ""
    property bool concurrent: false       // a spare ap interface keeps Wi-Fi up
    property string uplink: ""            // connection being shared, or ""
    property var clients: []
    property string stationBand: ""       // what wlo1 is joined on, if anything
    property int stationChannel: 0

    // On ap0 the hotspot must sit on wlo1's channel (one channel per radio),
    // and this card can only host on 2.4 GHz -- see hotspot.py cmd_up. So
    // when wlo1 is on 5 GHz, starting means moving Wi-Fi to 2.4 GHz first.
    readonly property bool followsWifi: root.concurrent && root.stationChannel > 0
    readonly property bool needsWifiMove: root.followsWifi && root.stationBand === "a" && !root.active

    readonly property bool active: root.state === "on"
    readonly property bool transitioning: root.state === "starting" || root.state === "stopping" || root.busy

    // Whether switching on will take down the Wi-Fi link the uplink rides on.
    readonly property bool dropsWifi: !root.concurrent && Network.wifiConnected && !root.active

    readonly property string summary: {
        if (!root.known) return "";
        if (root.state === "starting") return "Starting…";
        if (root.state === "stopping") return "Stopping…";
        if (!root.active) return "Off";
        const n = root.clients.length;
        return "On · " + root.ssid + " · " + n + (n === 1 ? " device" : " devices");
    }

    // --- Demand -----------------------------------------------------------
    property var statusConsumers: ({})

    function wantStatus(id) {
        if (root.statusConsumers[id]) return;
        const next = {};
        for (const k in root.statusConsumers) next[k] = true;
        next[id] = true;
        root.statusConsumers = next;
    }

    function dropStatus(id) {
        if (!root.statusConsumers[id]) return;
        const next = {};
        for (const k in root.statusConsumers) { if (k !== id) next[k] = true; }
        root.statusConsumers = next;
    }

    readonly property bool watching: Object.keys(root.statusConsumers).length > 0

    Process {
        id: monitorProc
        running: root.watching
        command: ["python3", root.script, "monitor"]

        stdout: SplitParser {
            onRead: (line) => {
                let s;
                try { s = JSON.parse(line); } catch (e) { return; }
                root.exists = s.exists;
                root.ssid = s.ssid;
                root.band = s.band;
                root.hidden = s.hidden;
                root.state = s.state;
                root.iface = s.iface;
                root.concurrent = s.concurrent;
                root.uplink = s.uplink;
                root.clients = s.clients;
                root.stationBand = s.stationBand || "";
                root.stationChannel = s.stationChannel || 0;
                root.known = true;
            }
        }
    }

    // --- Errors -------------------------------------------------------------
    property string lastError: ""
    property bool busy: false

    function clearError() { root.lastError = ""; }

    // nmcli's errors lead with "Error: Connection activation failed: " and
    // then the reason; the reason is the part worth showing.
    function tidyError(text, fallback) {
        const t = (text || "").trim();
        if (t === "") return fallback;
        const lines = t.split("\n").filter(l => l.trim() !== "");
        let last = lines[lines.length - 1];
        last = last.replace(/^Error:\s*/, "").replace(/^Connection activation failed:\s*/, "");
        return last || fallback;
    }

    // --- On / off -----------------------------------------------------------
    function setEnabled(on, moveWifi) {
        if (root.busy) return;
        root.clearError();
        if (on && !root.exists) {
            root.lastError = "Set a name and password first.";
            return;
        }
        root.busy = true;
        toggleProc.command = on
            ? ["python3", root.script, "up", root.iface || "wlo1"].concat(moveWifi ? ["--move-wifi"] : [])
            : ["python3", root.script, "down"];   // also releases ap0, restores Wi-Fi band
        toggleProc.running = true;
    }

    function toggle() { root.setEnabled(!root.active); }

    Process {
        id: toggleProc
        stderr: StdioCollector {}
        onExited: (code) => {
            root.busy = false;
            if (code !== 0)
                root.lastError = root.tidyError(toggleProc.stderr.text.replace(/^WIFI_ON_5GHZ:\s*/, ""),
                                                "Could not change the hotspot.");
        }
    }

    // --- Password (read on demand, never cached beyond the field) -----------
    signal secretLoaded(string psk)

    function loadSecret() { secretProc.running = true; }

    Process {
        id: secretProc
        command: ["python3", root.script, "secret"]
        stdout: StdioCollector {
            onStreamFinished: root.secretLoaded(secretProc.stdout.text.replace(/\n$/, ""))
        }
    }

    // --- Save ---------------------------------------------------------------
    // Settings arrive on stdin as one JSON line. If the hotspot is running, it
    // is restarted so phones see the new name/password straight away.
    signal saved()

    property string pendingSave: ""
    property bool restartAfterSave: false

    function save(ssid, psk, band, hidden) {
        if (root.busy) return;
        root.clearError();
        root.busy = true;
        root.restartAfterSave = root.active;
        root.pendingSave = JSON.stringify({ ssid: ssid, psk: psk, band: band, hidden: hidden }) + "\n";
        saveProc.running = true;
    }

    Process {
        id: saveProc
        command: ["python3", root.script, "save"]
        stdinEnabled: true
        onStarted: {
            saveProc.write(root.pendingSave);
            root.pendingSave = "";
        }
        stderr: StdioCollector {}
        onExited: (code) => {
            root.busy = false;
            if (code !== 0) {
                root.lastError = root.tidyError(saveProc.stderr.text, "Could not save.");
                return;
            }
            root.saved();
            if (root.restartAfterSave) root.setEnabled(true);
        }
    }
}
