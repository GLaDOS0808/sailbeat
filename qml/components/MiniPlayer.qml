import QtQuick 2.6
import Sailfish.Silica 1.0

Item {
    id: root
    property bool barVisible: app.currentTrack !== null
    height: barVisible ? Theme.itemSizeMedium : 0

    // Sailfish-native translucent notice banner (no hard borders)
    Item {
        id: noticeBar
        z: 100
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: root.barVisible ? root.top : root.bottom
        height: noticeLabel.implicitHeight + 2 * Theme.paddingMedium
        opacity: app.errorBanner !== "" ? 1.0 : 0.0
        visible: opacity > 0.0

        Behavior on opacity { FadeAnimation {} }

        PanelBackground {
            anchors.fill: parent
            position: Dock.Bottom
        }

        Label {
            id: noticeLabel
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: Theme.horizontalPageMargin
            anchors.rightMargin: Theme.horizontalPageMargin
            anchors.verticalCenter: parent.verticalCenter
            text: app.errorBanner
            color: Theme.highlightColor
            font.pixelSize: Theme.fontSizeSmall
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
        }
    }

    Item {
        anchors.fill: parent
        visible: root.barVisible

        PanelBackground {
            anchors.fill: parent
            position: Dock.Bottom
        }

        // Subtle progress hairline along top edge
        Rectangle {
            anchors.top: parent.top
            anchors.left: parent.left
            width: app.trackDurationMs > 0 ? parent.width * Math.min(1.0, player.position / app.trackDurationMs) : 0
            height: Math.max(2, Theme.dp(2))
            color: Theme.highlightColor
        }

        BackgroundItem {
            id: tapArea
            anchors.left: parent.left
            anchors.right: controlsRow.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            onClicked: app.openNowPlaying()

            Row {
                anchors.fill: parent
                anchors.leftMargin: Theme.horizontalPageMargin
                anchors.rightMargin: Theme.paddingSmall
                spacing: Theme.paddingMedium

                Item {
                    width: Theme.itemSizeSmall - Theme.paddingSmall
                    height: width
                    anchors.verticalCenter: parent.verticalCenter

                    Rectangle {
                        anchors.fill: parent
                        color: Theme.rgba(Theme.highlightBackgroundColor, Theme.highlightBackgroundOpacity)
                        visible: thumbImg.status !== Image.Ready
                    }

                    Image {
                        id: thumbImg
                        anchors.fill: parent
                        source: app.currentTrack ? (app.currentTrack.thumb || "") : ""
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                    }
                }

                Column {
                    width: parent.width - (Theme.itemSizeSmall - Theme.paddingSmall) - Theme.paddingMedium
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 2

                    Row {
                        width: parent.width
                        spacing: Theme.paddingSmall

                        Label {
                            width: Math.min(implicitWidth, parent.width - (mpExplicit.visible ? mpExplicit.width + Theme.paddingSmall : 0))
                            text: app.currentTrack ? app.currentTrack.title : ""
                            font.pixelSize: Theme.fontSizeSmall
                            color: tapArea.highlighted ? Theme.highlightColor : Theme.primaryColor
                            truncationMode: TruncationMode.Fade
                        }

                        ExplicitBadge {
                            id: mpExplicit
                            visible: !!(app.currentTrack && app.currentTrack.isExplicit)
                            anchors.verticalCenter: parent.verticalCenter
                            highlighted: tapArea.highlighted
                            badgeSize: Math.round(Theme.fontSizeExtraSmall * 0.92)
                        }
                    }

                    Label {
                        width: parent.width
                        text: app.loadingTrack ? "Loading stream..." : (app.currentTrack ? app.currentTrack.artist : "")
                        font.pixelSize: Theme.fontSizeExtraSmall
                        color: tapArea.highlighted ? Theme.secondaryHighlightColor : Theme.secondaryColor
                        truncationMode: TruncationMode.Fade
                    }
                }
            }
        }

        Row {
            id: controlsRow
            anchors.right: parent.right
            anchors.rightMargin: Theme.paddingSmall
            anchors.verticalCenter: parent.verticalCenter
            spacing: 0

            IconButton {
                id: playBtn
                anchors.verticalCenter: parent.verticalCenter
                icon.source: app.isPlaying ? "image://theme/icon-m-pause" : "image://theme/icon-m-play"
                onClicked: app.togglePlayPause()
            }

            IconButton {
                id: nextBtn
                anchors.verticalCenter: parent.verticalCenter
                icon.source: "image://theme/icon-m-next"
                onClicked: app.playNext()
            }
        }
    }
}
