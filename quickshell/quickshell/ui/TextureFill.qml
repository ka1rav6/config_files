import QtQuick
import Quickshell.Widgets
import qs

// One texture tile repeated over this item, clipped to rounded corners.
// Card draws the chosen texture with it; the Settings swatches draw each one.
ClippingRectangle {
    id: root

    property string texture: Textures.current
    property color tint: Theme.text
    property real strength: Textures.opacity
    readonly property var tile: Textures.find(root.texture)

    color: "transparent"

    Image {
        anchors.fill: parent
        source: Textures.source(root.texture, root.tint)
        sourceSize: root.tile ? Qt.size(root.tile.w, root.tile.h) : Qt.size(1, 1)
        fillMode: Image.Tile
        horizontalAlignment: Image.AlignLeft
        verticalAlignment: Image.AlignTop
        opacity: root.strength
    }
}
