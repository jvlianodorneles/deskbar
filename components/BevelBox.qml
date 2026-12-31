import QtQuick
import qs.Commons as Commons
import "../DeskbarModel.js" as Model

// Crisp 1px/2px Haiku-style bevel container that adapts automatically to light
// and dark Omarchy themes using the active bar background luminance.
Item {
  id: root

  property bool sunken: false
  property int bevelWidth: 1
  property color fillColor: Commons.Color.bar.background
  property bool drawTop: true
  property bool drawLeft: true
  property bool drawRight: true
  property bool drawBottom: true

  readonly property bool lightTheme: Model.isLightColor(Commons.Color.bar.background)
  readonly property color highlightColor: lightTheme
    ? Qt.rgba(1, 1, 1, 0.92)
    : Model.mixColor(Commons.Color.bar.background, Qt.rgba(1, 1, 1, 1), 0.22)
  readonly property color shadowColor: lightTheme
    ? Model.mixColor(Commons.Color.bar.background, Qt.rgba(0, 0, 0, 1), 0.38)
    : Model.mixColor(Commons.Color.bar.background, Qt.rgba(0, 0, 0, 1), 0.55)
  readonly property color outerBorderColor: lightTheme
    ? Model.mixColor(Commons.Color.bar.background, Qt.rgba(0, 0, 0, 1), 0.50)
    : Model.mixColor(Commons.Color.bar.background, Qt.rgba(0, 0, 0, 1), 0.72)

  readonly property color topLeftColor: sunken ? shadowColor : highlightColor
  readonly property color bottomRightColor: sunken ? highlightColor : shadowColor

  Rectangle {
    anchors.fill: parent
    color: root.fillColor
  }

  // Top bevel
  Rectangle {
    visible: root.drawTop && root.bevelWidth > 0
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    height: root.bevelWidth
    color: root.topLeftColor
  }

  // Left bevel
  Rectangle {
    visible: root.drawLeft && root.bevelWidth > 0
    anchors.top: parent.top
    anchors.bottom: parent.bottom
    anchors.left: parent.left
    width: root.bevelWidth
    color: root.topLeftColor
  }

  // Bottom bevel
  Rectangle {
    visible: root.drawBottom && root.bevelWidth > 0
    anchors.bottom: parent.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    height: root.bevelWidth
    color: root.bottomRightColor
  }

  // Right bevel
  Rectangle {
    visible: root.drawRight && root.bevelWidth > 0
    anchors.top: parent.top
    anchors.bottom: parent.bottom
    anchors.right: parent.right
    width: root.bevelWidth
    color: root.bottomRightColor
  }
}
