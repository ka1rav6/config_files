import QtQuick
import qs

// A texture, shown as itself on the theme's own card colour. Stronger than the
// live setting, so faint textures can still be told apart at this size.
Rectangle {
    id: root

    required property string texture
    required property string label
    readonly property bool current: Settings.appearance.texture === root.texture

    height: 72
    radius: Appearance.radiusInner
    color: Theme.surface
    border.width: root.current ? 2 : 1
    border.color: root.current ? Theme.accent
        : mouse.containsMouse ? Theme.border : Theme.wash(Theme.border, 0.4)

    TextureFill {
        anchors.fill: parent
        anchors.margins: root.border.width
        radius: parent.radius
        texture: root.texture
        strength: 0.3
        visible: root.texture !== "none"
    }

    Rectangle {
        anchors.centerIn: parent
        width: Math.min(name.implicitWidth + Appearance.sm * 2, parent.width - 4)
        height: name.implicitHeight + Appearance.xs * 2
        radius: Appearance.radiusSmall
        color: Theme.surface

        Text {
            id: name
            anchors.centerIn: parent
            width: Math.min(implicitWidth, parent.width)
            text: root.label
            color: root.current ? Theme.accent : Theme.text
            font.family: Appearance.font
            font.pixelSize: Appearance.fontCaption
            elide: Text.ElideRight
        }
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: Settings.appearance.texture = root.texture
    }
}
