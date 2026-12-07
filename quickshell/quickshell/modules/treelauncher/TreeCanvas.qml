import QtQuick
import QtQuick.Shapes
import Quickshell
import qs

// =============================================================================
// TreeCanvas — draws what TreeLauncher.layout worked out.
// =============================================================================
// Nothing here decides anything: it reads `launcher.layout` and paints it.
// Every coordinate in that layout is in LAYOUT SPACE, whose origin is the top
// of the first row; `offset` below is the one place it becomes screen space.
// Keeping the sums in one line means a row, its edge and its label cannot
// drift apart.
//
// WHY ONE Shape PER EDGE
//   ShapePath is not an Item, so a Repeater cannot produce them -- a Repeater
//   only instantiates Items. One Shape per edge is the straightforward way
//   round it, and there are around forty edges on screen, each a single cubic.
//   CurveRenderer keeps them on the GPU.
// =============================================================================

Item {
    id: canvas

    required property var launcher

    readonly property var layout: canvas.launcher.layout
    readonly property real centreY: canvas.height * 0.5

    // The band the tree is allowed to use: clear of the bar at the top, clear
    // of the hint line at the bottom.
    readonly property real topEdge: Appearance.barClearance + 24
    readonly property real bottomEdge: canvas.height - 64
    readonly property real band: canvas.bottomEdge - canvas.topEdge

    // Layout space -> screen space, and the only place the two meet.
    //
    // A tree that FITS is centred as a whole, so it hangs evenly either side
    // of the band whatever happens to be selected. Pinning the selection to
    // the middle of the screen instead is what used to drop an empty query --
    // whose first row is usually the selected one -- halfway down the output
    // with the entire rest of it below the bottom edge.
    //
    // A tree that does NOT fit keeps the selection centred, because that is
    // what makes the arrow keys feel like they move the tree rather than the
    // cursor -- but clamped, so there is never dead space above the first row
    // or below the last.
    property real offset: {
        const h = canvas.layout.height;
        if (h <= canvas.band)
            return canvas.topEdge + (canvas.band - h) / 2;

        const want = canvas.centreY - canvas.layout.anchorY;
        return Math.max(canvas.bottomEdge - h, Math.min(canvas.topEdge, want));
    }

    // Where the root ring, the trunk and the typed letters sit. It follows the
    // selection through `offset` rather than being pinned to the middle: with
    // the tree clamped, a fixed ring would stop being the point the branches
    // actually leave from.
    readonly property real rootY: canvas.layout.anchorY + canvas.offset

    Behavior on offset {
        enabled: !Appearance.motionless
        NumberAnimation {
            duration: Appearance.durationNormal
            easing.type: Appearance.easeStandard
        }
    }

    readonly property color lit: Theme.accent
    readonly property color dim: Theme.wash(Theme.text, 0.3)

    // --- branches -----------------------------------------------------------
    Repeater {
        model: canvas.layout.edges

        Shape {
            id: edge

            required property var modelData

            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            asynchronous: false

            readonly property real x1: edge.modelData.x1
            readonly property real y1: edge.modelData.y1 + canvas.offset
            readonly property real x2: edge.modelData.x2
            readonly property real y2: edge.modelData.y2 + canvas.offset

            ShapePath {
                fillColor: "transparent"
                strokeColor: edge.modelData.lit ? canvas.lit : canvas.dim
                strokeWidth: edge.modelData.lit ? 2 : 1
                capStyle: ShapePath.RoundCap

                startX: edge.x1
                startY: edge.y1

                // Horizontal tangents at both ends: the line leaves its parent
                // flat and arrives flat, so a branch reads as growing sideways
                // rather than as a diagonal pointing at something.
                PathCubic {
                    x: edge.x2
                    y: edge.y2
                    relativeControl1X: (edge.x2 - edge.x1) * 0.5
                    relativeControl1Y: 0
                    control2X: edge.x2 - (edge.x2 - edge.x1) * 0.5
                    control2Y: edge.y2
                }
            }
        }
    }

    // --- the letters each branch consumes ------------------------------------
    Repeater {
        model: canvas.layout.edges

        Text {
            required property var modelData

            visible: modelData.label !== ""
            text: modelData.label
            color: modelData.lit ? canvas.lit : Theme.muted
            opacity: modelData.lit ? 1 : 0.75
            font.family: Appearance.font
            font.pixelSize: Appearance.fontSmall
            font.weight: modelData.lit ? Appearance.weightMedium : Appearance.weightNormal

            // Right-aligned into the gap before the node it arrives at, and
            // lifted clear of the curve.
            x: modelData.x2 - 14 - width
            y: modelData.y2 + canvas.offset - 22
        }
    }

    // --- junctions ------------------------------------------------------------
    Repeater {
        model: canvas.layout.stems

        Rectangle {
            required property var modelData

            width: 5
            height: 5
            radius: 3
            color: modelData.lit ? canvas.lit : canvas.dim
            x: modelData.x - 2.5
            y: modelData.y + canvas.offset - 2.5
        }
    }

    // --- rows: apps and collapsed branches ------------------------------------
    Repeater {
        model: canvas.layout.rows

        Item {
            id: row

            required property var modelData

            readonly property bool isApp: row.modelData.kind === "app"
            readonly property bool selected: row.modelData.selected === true

            x: row.modelData.x
            y: row.modelData.y + canvas.offset - height / 2
            width: canvas.width - x
            height: row.selected ? canvas.launcher.selectedRowHeight : canvas.launcher.rowHeight

            // --- an app ---------------------------------------------------
            Image {
                id: appIcon

                visible: row.isApp
                width: row.selected ? 54 : 34
                height: width
                anchors.verticalCenter: parent.verticalCenter
                source: row.isApp
                    ? Quickshell.iconPath(row.modelData.app.icon, "application-x-executable")
                    : ""
                sourceSize.width: 108
                sourceSize.height: 108
                asynchronous: true
                smooth: true

                Behavior on width {
                    enabled: !Appearance.motionless
                    NumberAnimation { duration: Appearance.durationFast }
                }
            }

            Column {
                visible: row.isApp
                anchors.left: appIcon.right
                anchors.leftMargin: 18
                anchors.verticalCenter: parent.verticalCenter
                spacing: 3

                Text {
                    text: row.isApp ? row.modelData.app.name : ""
                    color: row.selected ? Theme.text : Theme.wash(Theme.text, 0.72)
                    font.family: Appearance.font
                    font.pixelSize: row.selected ? Appearance.fontHeading : Appearance.fontTitle
                    font.weight: row.selected ? Appearance.weightMedium : Appearance.weightNormal
                }

                Text {
                    visible: row.selected && text !== ""
                    text: row.isApp
                        ? (row.modelData.app.genericName || row.modelData.app.comment || "")
                        : ""
                    color: Theme.muted
                    font.family: Appearance.font
                    font.pixelSize: Appearance.fontSmall
                }

                // The desktop file's own extra entries (New Window, New
                // Incognito Window). Four at most: past that they stop being a
                // shortcut and start being a menu.
                Row {
                    visible: row.selected
                    spacing: 6

                    Repeater {
                        model: row.isApp ? (row.modelData.app.actions || []).slice(0, 4) : []

                        Rectangle {
                            required property var modelData

                            height: 22
                            width: actionText.width + 18
                            radius: Appearance.radiusSmall
                            color: actionMouse.containsMouse ? Theme.hover
                                 : Theme.wash(Theme.text, 0.08)

                            Text {
                                id: actionText

                                anchors.centerIn: parent
                                text: parent.modelData.name
                                color: Theme.muted
                                font.family: Appearance.font
                                font.pixelSize: Appearance.fontCaption
                            }

                            MouseArea {
                                id: actionMouse

                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    canvas.launcher.hide();
                                    AppSearch.remember(row.modelData.app.id);
                                    parent.modelData.execute();
                                }
                            }
                        }
                    }
                }
            }

            // --- a branch still holding several apps -----------------------
            Rectangle {
                id: groupDot

                visible: !row.isApp
                width: 9
                height: 9
                radius: 5
                color: "transparent"
                border.width: 1.5
                border.color: canvas.dim
                anchors.verticalCenter: parent.verticalCenter
            }

            Row {
                visible: !row.isApp
                anchors.left: groupDot.right
                anchors.leftMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                spacing: 7

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: row.isApp ? "" : row.modelData.apps.length
                    color: Theme.muted
                    font.family: Appearance.font
                    font.pixelSize: Appearance.fontSmall
                }

                // Two icons as a hint at what is down there. More would make a
                // collapsed branch look like an expanded one.
                Repeater {
                    model: row.isApp ? [] : row.modelData.apps.slice(0, 2)

                    Image {
                        required property var modelData

                        width: 18
                        height: 18
                        anchors.verticalCenter: parent.verticalCenter
                        source: Quickshell.iconPath(modelData.icon, "application-x-executable")
                        sourceSize.width: 36
                        sourceSize.height: 36
                        asynchronous: true
                        smooth: true
                        opacity: 0.8
                    }
                }
            }

            // Hover aims, click launches. A collapsed branch aims at its first
            // app instead, which is what opens it -- the branch the cursor is
            // in is the branch that unfolds.
            MouseArea {
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: 420
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onEntered: canvas.launcher.selectedId = row.isApp
                    ? row.modelData.app.id : row.modelData.apps[0].id
                onClicked: if (row.isApp) canvas.launcher.launch(row.modelData.app)
            }
        }
    }

    // --- the trunk: the query, spelled out ------------------------------------
    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            fillColor: "transparent"
            strokeColor: canvas.lit
            strokeWidth: 2
            capStyle: ShapePath.RoundCap

            startX: canvas.launcher.rootX
            startY: canvas.rootY
            PathLine {
                x: canvas.layout.trunkX
                y: canvas.rootY
            }
        }
    }

    // The ring the whole tree grows out of.
    Rectangle {
        width: 17
        height: 17
        radius: 9
        color: "transparent"
        border.width: 2
        border.color: canvas.lit
        x: canvas.launcher.rootX - 8.5
        y: canvas.rootY - 8.5
    }

    Repeater {
        model: canvas.launcher.query.length

        Item {
            required property int index

            readonly property real cx: canvas.launcher.rootX
                + (index + 1) * canvas.launcher.charStep

            Rectangle {
                width: 5
                height: 5
                radius: 3
                color: canvas.lit
                x: parent.cx - 2.5
                y: canvas.rootY - 2.5
            }

            Text {
                text: canvas.launcher.query.charAt(parent.index) === " "
                    ? "·" : canvas.launcher.query.charAt(parent.index)
                color: Theme.text
                font.family: Appearance.font
                font.pixelSize: Appearance.fontTitle
                x: parent.cx - width / 2 - canvas.launcher.charStep / 2
                y: canvas.rootY - height - 8
            }
        }
    }

    // --- nothing found ---------------------------------------------------------
    Text {
        visible: canvas.layout.rows.length === 0
        x: canvas.layout.trunkX + 30
        y: canvas.rootY - height / 2
        text: "Nothing matches “" + canvas.launcher.query + "”"
        color: Theme.muted
        font.family: Appearance.font
        font.pixelSize: Appearance.fontLabel
    }

    Text {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Appearance.xl
        text: "type to walk the tree   ↑↓ aim   ⏎ launch   esc clear, then close"
        color: Theme.muted
        opacity: 0.55
        font.family: Appearance.font
        font.pixelSize: Appearance.fontCaption
    }
}
