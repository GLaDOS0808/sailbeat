import QtQuick 2.6
import Sailfish.Silica 1.0

Rectangle {
    id: badge
    property bool highlighted: false
    property real badgeSize: Math.round(Theme.fontSizeExtraSmall * 1.05)

    width: badgeSize
    height: badgeSize
    radius: Math.max(2, Math.round(Theme.dp(3)))
    color: Theme.rgba(highlighted ? Theme.highlightColor : Theme.secondaryColor, 0.24)
    border.color: Theme.rgba(highlighted ? Theme.highlightColor : Theme.secondaryColor, 0.58)
    border.width: Math.max(1, Math.round(Theme.dp(1)))

    Label {
        anchors.centerIn: parent
        text: "E"
        font.pixelSize: Math.max(10, Math.round(badge.badgeSize * 0.68))
        font.bold: true
        color: badge.highlighted ? Theme.highlightColor : Theme.primaryColor
    }
}
