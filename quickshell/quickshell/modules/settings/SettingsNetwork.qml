import QtQuick
import Quickshell
import qs

// =============================================================================
// Settings — Network and Bluetooth.
// =============================================================================
// Both on one page deliberately: they are the same kind of thing (radios you
// turn on and devices you connect to), they are short, and splitting them would
// mean two sidebar entries that are each half empty.
//
// Scanning is gated on this page being visible, exactly as it is in the Control
// Center -- see the Bindings at the bottom. Leaving Settings open on another
// page does not leave the radios scanning.
// =============================================================================

Column {
    id: root

    spacing: Appearance.lg
    bottomPadding: Appearance.xl

    // Scanning costs battery, so it runs only while this page exists. The page
    // is inside a Loader in SettingsWindow.qml, so leaving it destroys this
    // object and releases the demand. Wi-Fi is a named demand rather than a
    // Binding -- see scanConsumers in services/Network.qml for why.
    Component.onCompleted: Network.wantScan("settings-network")
    Component.onDestruction: Network.dropScan("settings-network")

    Binding {
        target: Bluetooth
        property: "scanning"
        value: Bluetooth.enabled
    }

    // --- Wi-Fi -----------------------------------------------------------
    SettingsGroup {
        width: parent.width
        title: "WI-FI"
        subtitle: Network.summary + (Network.signalStrength > 0 ? " · " + Network.signalStrength + "% signal" : "")

        SettingRow {
            width: parent.width
            label: "Wi-Fi"
            description: Network.wifiHardwareEnabled
                ? "Radio power" : "Disabled by a hardware switch"
            Toggle {
                checked: Network.wifiEnabled
                enabled: Network.wifiHardwareEnabled
                onToggled: (v) => Network.setWifiEnabled(v)
            }
        }

        Repeater {
            model: Network.wifiEnabled ? Network.networks.slice(0, 10) : []

            Rectangle {
                id: row

                required property var modelData

                // Whether this row's Forget button is armed. Per row, so
                // arming one disarms nothing else and nothing else arms it.
                property bool confirming: false
        property bool confirmingMove: false

                width: parent.width
                height: Appearance.controlHeight
                radius: Appearance.radiusInner
                color: modelData.connected ? Theme.wash(Theme.accent, 0.16)
                     : netMouse.containsMouse ? Theme.hover : "transparent"

                Behavior on color {
                    enabled: !Appearance.motionless
                    ColorAnimation { duration: Appearance.durationFast }
                }

                Icon {
                    id: netIcon
                    // Via the service, not modelData.signalStrength directly:
                    // that property is a 0.0-1.0 fraction, so comparing it
                    // against 75/50/25 here always picked the weakest icon.
                    name: "wifi-" + Network.signalBarsFor(modelData)
                    size: Appearance.iconSize
                    color: modelData.connected ? Theme.accent : Theme.muted
                    anchors.left: parent.left
                    anchors.leftMargin: Appearance.sm
                    anchors.verticalCenter: parent.verticalCenter
                }

                Text {
                    anchors.left: netIcon.right
                    anchors.leftMargin: Appearance.sm
                    anchors.right: netState.left
                    anchors.rightMargin: Appearance.sm
                    anchors.verticalCenter: parent.verticalCenter
                    text: modelData.name
                    color: Theme.text
                    font.family: Appearance.font
                    font.pixelSize: Appearance.fontBody
                    elide: Text.ElideRight
                }

                Text {
                    id: netState
                    anchors.right: forgetButton.left
                    anchors.rightMargin: Appearance.sm
                    anchors.verticalCenter: parent.verticalCenter
                    text: modelData.connected ? "Connected"
                        : modelData.known ? "Saved"
                        : Network.signalPercent(modelData) + "%"
                    color: modelData.connected ? Theme.accent : Theme.muted
                    font.family: Appearance.font
                    font.pixelSize: Appearance.fontCaption
                }

                MouseArea {
                    id: netMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        row.confirming = false;
                        // A passphrase prompt belongs in the Control Center,
                        // which is built around one-handed operation. From here
                        // an unknown network opens the proper editor.
                        if (modelData.connected) Network.disconnect();
                        else if (Network.needsPassphrase(modelData)) {
                            Shell.close("settings");
                            Shell.open("control-center");
                            Shell.panels["control-center"].page = "wifi";
                        } else Network.connect(modelData);
                    }
                }

                // Forget, so a router whose password changed can be re-joined
                // at all: a `known` network never prompts, so until the stored
                // profile is deleted (or overwritten from the Control Center's
                // key button) the stale secret is retried forever.
                //
                // DECLARED AFTER THE ROW'S MouseArea ON PURPOSE -- later
                // siblings are on top, and a fill-the-row MouseArea written
                // after this would swallow every click aimed at it.
                //
                // Confirmed in place rather than with a dialog: the first click
                // turns the icon into the word, the second does it. A Settings
                // list row is not worth a modal, but deleting a passphrase you
                // may not have written down anywhere is worth a second look.
                Button {
                    id: forgetButton

                    visible: modelData.known
                    width: visible ? implicitWidth : 0
                    height: Appearance.controlHeight
                    anchors.right: parent.right
                    anchors.rightMargin: Appearance.sm
                    anchors.verticalCenter: parent.verticalCenter
                    text: row.confirming ? "Forget?" : ""
                    icon: row.confirming ? "" : "trash"
                    variant: row.confirming ? "danger" : "ghost"
                    onClicked: {
                        if (row.confirming) {
                            Network.forget(modelData);
                            row.confirming = false;
                            confirmTimeout.stop();
                        } else {
                            row.confirming = true;
                            confirmTimeout.restart();
                        }
                    }
                }

                // An armed Forget that is walked away from disarms itself, so
                // it can never be the thing sitting under the next stray click.
                Timer {
                    id: confirmTimeout
                    interval: 4000
                    onTriggered: row.confirming = false
                }
            }
        }

        SettingRow {
            width: parent.width
            label: "Advanced"
            description: "Static addresses, VPNs, editing saved profiles"
            Button {
                text: "nm-connection-editor"
                variant: "soft"
                onClicked: {
                    Quickshell.execDetached(["nm-connection-editor"]);
                    Shell.close("settings");
                }
            }
        }
    }

    // --- Hotspot -----------------------------------------------------------
    // Edits are staged in the fields and only reach NetworkManager on Save, so
    // a half-typed password is never applied. The saved password is read in
    // from the profile when this page opens (masked) so Save always sends a
    // complete secret.
    SettingsGroup {
        id: hotspotGroup

        width: parent.width
        title: "HOTSPOT"
        subtitle: Hotspot.summary

        // Staged form values.
        property string editSsid: ""
        property string editPsk: ""
        property string editBand: "bg"
        property bool editHidden: false
        property string savedPsk: ""
        property bool pskLoaded: false
        property bool formLoaded: false

        // Armed when switching on would drop the current Wi-Fi: the first
        // toggle says so, the second does it.
        property bool confirming: false
        property bool confirmingMove: false

        readonly property bool ssidValid: editSsid.trim().length > 0 && editSsid.trim().length <= 32
        readonly property bool pskValid: editPsk.length >= 8 && editPsk.length <= 63
        readonly property bool dirty: !Hotspot.exists
            || editSsid !== Hotspot.ssid
            || editPsk !== savedPsk
            || editHidden !== Hotspot.hidden

        readonly property string validation: {
            if (!ssidValid) return "Name must be 1–32 characters.";
            if (!pskValid) return "Password must be 8–63 characters.";
            return "";
        }

        function loadForm() {
            if (!Hotspot.known) return;
            // A profile left with an empty or placeholder name gets the
            // machine's name suggested instead.
            editSsid = (Hotspot.ssid && Hotspot.ssid !== "unknown") ? Hotspot.ssid : "Laptop Hotspot";
            editBand = Hotspot.band;
            editHidden = Hotspot.hidden;
            formLoaded = true;
        }

        Component.onCompleted: {
            Hotspot.wantStatus("settings-network");
            Hotspot.clearError();
            Hotspot.loadSecret();
            loadForm();
        }
        Component.onDestruction: Hotspot.dropStatus("settings-network")

        Connections {
            target: Hotspot
            function onKnownChanged() { if (!hotspotGroup.formLoaded) hotspotGroup.loadForm(); }
            function onSecretLoaded(psk) {
                hotspotGroup.savedPsk = psk;
                hotspotGroup.editPsk = psk;
                hotspotGroup.pskLoaded = true;
            }
            function onSaved() {
                hotspotGroup.savedPsk = hotspotGroup.editPsk;
                hotspotGroup.formLoaded = false;   // re-sync from the next status line
            }
            function onSsidChanged() { if (!hotspotGroup.dirty) hotspotGroup.loadForm(); }
        }

        Timer {
            id: hotspotConfirmTimeout
            interval: 5000
            onTriggered: { hotspotGroup.confirming = false; hotspotGroup.confirmingMove = false; }
        }

        SettingRow {
            width: parent.width
            label: "Hotspot"
            description: {
                if (!Hotspot.known) return "Reading NetworkManager…";
                if (!Hotspot.exists) return "Set a name and password below, then Save.";
                if (hotspotGroup.confirmingMove)
                    return Network.ssid + " is on 5 GHz; the hotspot needs your Wi-Fi on 2.4 GHz. Wi-Fi drops for a few seconds and stays on 2.4 GHz until the hotspot is off. Toggle again to continue.";
                if (hotspotGroup.confirming)
                    return "This will disconnect from " + Network.ssid
                        + " — the Wi-Fi card can't join and host at once. Toggle again to continue.";
                if (Hotspot.active)
                    return Hotspot.uplink === "" ? "On, but no internet connection to share"
                        : "Sharing " + Hotspot.uplink + " on " + Hotspot.iface
                          // One channel per radio: wlo1 cannot roam to an AP
                          // on another channel while ap0 holds this one.
                          + (Hotspot.concurrent ? ". Wi-Fi can't switch access points while on — turn off if it drops" : "");
                if (Hotspot.needsWifiMove)
                    return "Will move " + Network.ssid + " to 2.4 GHz, then share it — Wi-Fi stays connected";
                if (Hotspot.concurrent && Hotspot.uplink !== "")
                    return "Will share " + Hotspot.uplink + " — Wi-Fi stays connected (" + Hotspot.iface + ")";
                if (Hotspot.dropsWifi)
                    return "Turning on disconnects " + Network.ssid + " (single Wi-Fi radio)";
                return Hotspot.uplink !== "" ? "Will share " + Hotspot.uplink
                                             : "No internet connection to share right now";
            }

            Toggle {
                id: hotspotToggle
                checked: Hotspot.active || Hotspot.state === "starting"
                enabled: Hotspot.known && Hotspot.exists && !Hotspot.transitioning
                onToggled: (v) => {
                    // Toggle flips `checked` itself, which would break the
                    // binding to the real state; put it back either way.
                    hotspotToggle.checked = Qt.binding(() => Hotspot.active || Hotspot.state === "starting");
                    if (v && Hotspot.needsWifiMove && !hotspotGroup.confirmingMove) {
                        hotspotGroup.confirmingMove = true;
                        hotspotConfirmTimeout.restart();
                        return;
                    }
                    if (v && Hotspot.dropsWifi && !hotspotGroup.confirming) {
                        hotspotGroup.confirming = true;
                        hotspotConfirmTimeout.restart();
                        return;
                    }
                    const move = v && hotspotGroup.confirmingMove;
                    hotspotGroup.confirming = false;
                    hotspotGroup.confirmingMove = false;
                    hotspotConfirmTimeout.stop();
                    Hotspot.setEnabled(v, move);
                }
            }
        }

        SettingRow {
            width: parent.width
            label: "Network name"
            HotspotField {
                text: hotspotGroup.editSsid
                onEdited: (t) => hotspotGroup.editSsid = t
                maxLength: 32
            }
        }

        SettingRow {
            width: parent.width
            label: "Password"
            description: hotspotGroup.pskLoaded || !Hotspot.exists ? "8–63 characters, WPA2" : "Loading saved password…"
            HotspotField {
                text: hotspotGroup.editPsk
                onEdited: (t) => hotspotGroup.editPsk = t
                secret: true
                maxLength: 63
            }
        }

        SettingRow {
            width: parent.width
            label: "Band"
            description: "This card can only host on 2.4 GHz — its regulatory rules allow joining 5 GHz networks but not broadcasting on them"
                + (Hotspot.followsWifi && Hotspot.stationBand === "bg" ? ". Uses channel " + Hotspot.stationChannel + ", same as your Wi-Fi" : "")
            Text {
                text: "2.4 GHz"
                color: Theme.muted
                font.family: Appearance.font
                font.pixelSize: Appearance.fontBody
            }
        }

        SettingRow {
            width: parent.width
            label: "Hidden network"
            description: "Don't broadcast the name; devices must type it to join"
            Toggle {
                checked: hotspotGroup.editHidden
                onToggled: (v) => hotspotGroup.editHidden = v
            }
        }

        SettingRow {
            width: parent.width
            label: Hotspot.lastError !== "" ? Hotspot.lastError
                 : hotspotGroup.dirty && hotspotGroup.validation !== "" ? hotspotGroup.validation
                 : hotspotGroup.dirty ? "Unsaved changes"
                 : "Saved"
            description: Hotspot.active && hotspotGroup.dirty ? "Saving restarts the hotspot; connected devices rejoin" : ""
            Row {
                spacing: Appearance.xs
                Button {
                    text: "Revert"
                    variant: "ghost"
                    visible: hotspotGroup.dirty && Hotspot.exists
                    onClicked: {
                        hotspotGroup.editPsk = hotspotGroup.savedPsk;
                        hotspotGroup.loadForm();
                        Hotspot.clearError();
                    }
                }
                Button {
                    text: "Save"
                    variant: "accent"
                    busy: Hotspot.busy
                    enabled: hotspotGroup.dirty && hotspotGroup.validation === "" && !Hotspot.busy
                        && (hotspotGroup.pskLoaded || !Hotspot.exists || hotspotGroup.editPsk !== "")
                    onClicked: Hotspot.save(hotspotGroup.editSsid.trim(), hotspotGroup.editPsk,
                                            hotspotGroup.editBand, hotspotGroup.editHidden)
                }
            }
        }

        // Connected devices, while on. From the kernel's neighbour table, so
        // a phone that just left can linger for a minute.
        Repeater {
            model: Hotspot.active ? Hotspot.clients : []

            Item {
                required property var modelData
                width: parent.width
                height: Appearance.controlHeight

                Icon {
                    id: clientIcon
                    name: "router"
                    size: Appearance.iconSize
                    color: Theme.muted
                    anchors.left: parent.left
                    anchors.leftMargin: Appearance.sm
                    anchors.verticalCenter: parent.verticalCenter
                }
                Text {
                    anchors.left: clientIcon.right
                    anchors.leftMargin: Appearance.sm
                    anchors.verticalCenter: parent.verticalCenter
                    text: modelData.ip
                    color: Theme.text
                    font.family: Appearance.font
                    font.pixelSize: Appearance.fontBody
                }
                Text {
                    anchors.right: parent.right
                    anchors.rightMargin: Appearance.sm
                    anchors.verticalCenter: parent.verticalCenter
                    text: modelData.mac
                    color: Theme.muted
                    font.family: Appearance.font
                    font.pixelSize: Appearance.fontCaption
                }
            }
        }
    }

    // A single-line input styled like the radar's passphrase box. `edited`
    // fires on typing only, so writing `text` from outside never loops back.
    component HotspotField: Rectangle {
        id: fieldRoot

        property string text: ""
        property bool secret: false
        property int maxLength: 32767
        signal edited(string text)

        width: 240
        height: Appearance.controlHeight
        radius: Appearance.radiusInner
        color: Theme.wash(Theme.bg, 0.6)
        border.width: 1
        border.color: input.activeFocus ? Theme.accent : Theme.wash(Theme.border, 0.4)

        TextInput {
            id: input
            anchors.fill: parent
            anchors.leftMargin: Appearance.sm
            anchors.rightMargin: fieldRoot.secret ? revealButton.width + Appearance.xs : Appearance.sm
            verticalAlignment: TextInput.AlignVCenter
            echoMode: fieldRoot.secret && !revealButton.revealed ? TextInput.Password : TextInput.Normal
            color: Theme.text
            font.family: Appearance.font
            font.pixelSize: Appearance.fontBody
            selectByMouse: true
            clip: true
            maximumLength: fieldRoot.maxLength
            text: fieldRoot.text
            onTextEdited: fieldRoot.edited(text)
        }

        Button {
            id: revealButton
            property bool revealed: false
            visible: fieldRoot.secret
            anchors.right: parent.right
            width: Appearance.controlHeight
            height: Appearance.controlHeight
            variant: "ghost"
            icon: revealed ? "eye-off" : "eye"
            onClicked: revealed = !revealed
        }
    }

    // --- Bluetooth ---------------------------------------------------------
    SettingsGroup {
        width: parent.width
        title: "BLUETOOTH"
        subtitle: Bluetooth.summary

        SettingRow {
            width: parent.width
            label: "Bluetooth"
            description: Bluetooth.available ? "Adapter power" : "No adapter found"
            Toggle {
                checked: Bluetooth.enabled
                enabled: Bluetooth.available
                onToggled: (v) => Bluetooth.setEnabled(v)
            }
        }

        Repeater {
            model: Bluetooth.enabled ? Bluetooth.pairedDevices : []

            BtRow {
                required property var modelData
                width: parent.width
                device: modelData
            }
        }

        Repeater {
            model: Bluetooth.enabled ? Bluetooth.availableDevices.slice(0, 8) : []

            BtRow {
                required property var modelData
                width: parent.width
                device: modelData
            }
        }

        SettingRow {
            width: parent.width
            label: "Advanced"
            description: "File transfer, full device management"
            Button {
                text: "blueman-manager"
                variant: "soft"
                onClicked: {
                    Quickshell.execDetached(["blueman-manager"]);
                    Shell.close("settings");
                }
            }
        }
    }
}
