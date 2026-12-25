import QtQuick 2.6
import Sailfish.Silica 1.0

CoverBackground {
    id: cover

    // Subtle full-bleed artwork background
    Image {
        anchors.fill: parent
        source: app.currentTrack ? (app.currentTrack.thumb || "") : ""
        fillMode: Image.PreserveAspectCrop
        opacity: 0.25
        asynchronous: true
    }

    Column {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Theme.paddingLarge
        spacing: Theme.paddingSmall

        // Square crisp album art or SailBeat badge
        Item {
            width: Math.min(parent.width, cover.height * 0.44)
            height: width
            anchors.horizontalCenter: parent.horizontalCenter

            Rectangle {
                anchors.fill: parent
                radius: Theme.paddingSmall
                color: Theme.rgba(Theme.highlightBackgroundColor, 0.2)
                visible: !coverArt.visible
            }

            Image {
                id: coverArt
                anchors.fill: parent
                source: app.currentTrack ? (app.currentTrack.thumb || "") : ""
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                visible: status === Image.Ready
            }

            Icon {
                anchors.centerIn: parent
                source: "image://theme/icon-l-music"
                color: Theme.highlightColor
                visible: !coverArt.visible
            }
        }

        Label {
            width: parent.width
            text: app.currentTrack ? app.currentTrack.title : "SailBeat"
            font.pixelSize: Theme.fontSizeSmall
            font.bold: true
            color: Theme.primaryColor
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
            horizontalAlignment: Text.AlignLeft
        }

        Label {
            width: parent.width
            text: app.currentTrack ? app.currentTrack.artist : "YouTube Music"
            font.pixelSize: Theme.fontSizeExtraSmall
            color: Theme.secondaryColor
            maximumLineCount: 1
            elide: Text.ElideRight
            horizontalAlignment: Text.AlignLeft
        }
    }

    CoverActionList {
        enabled: app.currentTrack !== null

        CoverAction {
            iconSource: app.isPlaying ? "image://theme/icon-cover-pause" : "image://theme/icon-cover-play"
            onTriggered: app.togglePlayPause()
        }

        CoverAction {
            iconSource: "image://theme/icon-cover-next-song"
            onTriggered: app.playNext()
        }
    }
}
