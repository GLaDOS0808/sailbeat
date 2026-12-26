import QtQuick 2.6
import Sailfish.Silica 1.0
import "../components"

CoverBackground {
    id: cover

    // Empty state using Jolla's standard CoverPlaceholder
    CoverPlaceholder {
        visible: app.currentTrack === null
        text: "SailBeat"
        icon.source: "image://theme/icon-l-music"
    }

    // Active playback state with Sailfish OpacityRampEffect backdrop
    Item {
        anchors.fill: parent
        visible: app.currentTrack !== null

        Image {
            id: backdropImg
            anchors.fill: parent
            source: app.currentTrack ? (app.currentTrack.thumb || "") : ""
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
        }

        OpacityRampEffect {
            sourceItem: backdropImg
            direction: OpacityRamp.TopToBottom
            slope: 1.5
            offset: 0.35
            opacity: 0.22
        }

        Column {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Theme.paddingLarge
            spacing: Theme.paddingSmall

            Item {
                width: Math.min(parent.width, cover.height * 0.44)
                height: width
                anchors.horizontalCenter: parent.horizontalCenter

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

            TextMetrics {
                id: covTitleMetrics
                font: covTitleLbl.font
                text: covTitleLbl.text
            }

            Row {
                width: parent.width
                spacing: Theme.paddingSmall / 2

                Label {
                    id: covTitleLbl
                    width: Math.min(Math.ceil(covTitleMetrics.advanceWidth) + 2, parent.width - (covExplicit.visible ? covExplicit.width + Theme.paddingSmall / 2 : 0))
                    text: app.currentTrack ? app.currentTrack.title : ""
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.primaryColor
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    horizontalAlignment: Text.AlignLeft
                }

                ExplicitBadge {
                    id: covExplicit
                    visible: !!(app.currentTrack && app.currentTrack.isExplicit)
                    anchors.verticalCenter: covTitleLbl.verticalCenter
                    badgeSize: Math.round(Theme.fontSizeExtraSmall * 0.88)
                }
            }

            Label {
                width: parent.width
                text: app.currentTrack ? app.currentTrack.artist : ""
                font.pixelSize: Theme.fontSizeExtraSmall
                color: Theme.secondaryColor
                maximumLineCount: 1
                elide: Text.ElideRight
                horizontalAlignment: Text.AlignLeft
            }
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
