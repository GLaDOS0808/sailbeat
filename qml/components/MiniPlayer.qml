import QtQuick 2.6
import Sailfish.Silica 1.0

Item {
    id: root
    property bool barVisible: app.currentTrack !== null
    height: barVisible ? Theme.itemSizeMedium + Theme.paddingSmall : 0

    // Floating Toast Banner anchored right above MiniPlayer (rotates cleanly with Page!)
    Rectangle {
        visible: app.errorBanner !== ""
        z: 100
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: root.barVisible ? root.top : root.bottom
        anchors.bottomMargin: Theme.paddingLarge
        width: Math.min(root.width - 2 * Theme.horizontalPageMargin, toastLabel.implicitWidth + 2 * Theme.paddingLarge)
        height: toastLabel.implicitHeight + 2 * Theme.paddingMedium
        radius: Theme.paddingSmall
        color: Theme.rgba(Theme.highlightDimmerColor, 0.94)
        border.color: Theme.rgba(Theme.highlightColor, 0.5)
        border.width: 1

        Label {
            id: toastLabel
            anchors.centerIn: parent
            width: Math.min(implicitWidth, root.width - 4 * Theme.horizontalPageMargin)
            text: app.errorBanner
            color: Theme.primaryColor
            font.pixelSize: Theme.fontSizeSmall
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
        }
    }

    Item {
        anchors.fill: parent
        visible: root.barVisible

        Rectangle {
            anchors.fill: parent
            color: Theme.rgba(Theme.highlightDimmerColor, 0.94)
        }

    // Subtle top progress bar
    Rectangle {
        anchors.top: parent.top
        anchors.left: parent.left
        width: app.trackDurationMs > 0 ? parent.width * Math.min(1.0, player.position / app.trackDurationMs) : 0
        height: 3
        color: Theme.highlightColor
    }

    MouseArea {
        anchors.fill: parent
        onClicked: app.openNowPlaying()
    }

    Row {
        anchors.fill: parent
        anchors.leftMargin: Theme.horizontalPageMargin
        anchors.rightMargin: Theme.paddingMedium
        spacing: Theme.paddingMedium

        Item {
            width: Theme.itemSizeSmall
            height: Theme.itemSizeSmall
            anchors.verticalCenter: parent.verticalCenter

            Rectangle {
                anchors.fill: parent
                radius: 4
                color: Theme.rgba(Theme.highlightBackgroundColor, 0.25)
            }

            Image {
                anchors.fill: parent
                source: app.currentTrack ? (app.currentTrack.thumb || "") : ""
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
            }
        }

        Column {
            width: parent.width - Theme.itemSizeSmall - playBtn.width - nextBtn.width - 3 * Theme.paddingMedium
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2

            Label {
                width: parent.width
                text: app.currentTrack ? app.currentTrack.title : ""
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.primaryColor
                truncationMode: TruncationMode.Fade
            }

            Label {
                width: parent.width
                text: app.loadingTrack ? "Loading stream..." : (app.currentTrack ? app.currentTrack.artist : "")
                font.pixelSize: Theme.fontSizeExtraSmall
                color: Theme.secondaryColor
                truncationMode: TruncationMode.Fade
            }
        }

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
