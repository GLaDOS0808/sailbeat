import QtQuick 2.6
import Sailfish.Silica 1.0

Rectangle {
    id: badge
    property bool highlighted: false
    property real badgeSize: Math.round(Theme.fontSizeExtraSmall * 1.1)

    width: badgeSize
    height: badgeSize
    radius: Math.max(2, Math.round(Theme.dp(3)))
    color: Theme.rgba(highlighted ? Theme.highlightColor : Theme.secondaryColor, 0.30)
    border.color: Theme.rgba(highlighted ? Theme.highlightColor : Theme.primaryColor, 0.65)
    border.width: Math.max(1, Math.round(Theme.dp(1)))

    Label {
        anchors.centerIn: parent
        text: "E"
        font.pixelSize: Math.max(11, Math.round(badge.badgeSize * 0.70))
        font.bold: true
        color: badge.highlighted ? Theme.highlightColor : Theme.primaryColor
    }
}
