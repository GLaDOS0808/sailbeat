import QtQuick 2.6
import Sailfish.Silica 1.0

ListItem {
    id: item
    property var trackData: ({})
    property bool isCurrent: app.currentTrack && trackData && trackData.videoId && app.currentTrack.videoId === trackData.videoId
    property bool showFavoriteAction: true

    signal playClicked()
    signal openDetailClicked()

    contentHeight: Theme.itemSizeMedium
    highlighted: down || isCurrent

    onClicked: {
        if (trackData.kind && trackData.kind !== "song" && trackData.browseId) {
            openDetailClicked()
        } else {
            playClicked()
        }
    }

    menu: ContextMenu {
        visible: !trackData.kind || trackData.kind === "song"

        MenuItem {
            text: "Play next"
            onClicked: app.playNextInQueue(trackData)
        }
        MenuItem {
            text: "Add to queue"
            onClicked: app.addToQueue(trackData)
        }
        MenuItem {
            text: "Start radio"
            onClicked: app.startRadioFor(trackData)
        }
        MenuItem {
            visible: showFavoriteAction
            text: app.isFavorite(trackData.videoId) ? "Remove favorite" : "Favorite & cache offline"
            onClicked: app.toggleFavorite(trackData)
        }
        MenuItem {
            visible: !!(trackData.albumId)
            text: "Go to album"
            onClicked: app.openBrowseDetail({
                "browseId": trackData.albumId,
                "title": trackData.album || "Album",
                "thumb": trackData.thumb || "",
                "kind": "album"
            })
        }
    }

    Row {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: Theme.horizontalPageMargin
        anchors.rightMargin: Theme.horizontalPageMargin
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.paddingMedium

        Item {
            width: Theme.itemSizeSmall
            height: Theme.itemSizeSmall
            anchors.verticalCenter: parent.verticalCenter

            Rectangle {
                anchors.fill: parent
                radius: (trackData.kind === "artist") ? width / 2 : 6
                color: Theme.rgba(Theme.highlightBackgroundColor, 0.22)
            }

            Image {
                anchors.fill: parent
                source: trackData.thumb || ""
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
            }

            Rectangle {
                anchors.fill: parent
                color: Theme.rgba(Theme.highlightDimmerColor, 0.45)
                visible: item.isCurrent
                Icon {
                    anchors.centerIn: parent
                    width: Theme.iconSizeSmall
                    height: Theme.iconSizeSmall
                    source: app.isPlaying ? "image://theme/icon-s-play" : "image://theme/icon-s-pause"
                    color: Theme.highlightColor
                }
            }
        }

        Column {
            width: parent.width - Theme.itemSizeSmall - rightCol.width - 2 * Theme.paddingMedium
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2

            Label {
                width: parent.width
                text: trackData.title || ""
                font.pixelSize: Theme.fontSizeMedium
                color: item.isCurrent ? Theme.highlightColor : Theme.primaryColor
                truncationMode: TruncationMode.Fade
            }

            Label {
                width: parent.width
                text: {
                    if (trackData.kind && trackData.kind !== "song") {
                        var k = trackData.kind.charAt(0).toUpperCase() + trackData.kind.slice(1)
                        return trackData.subtitle ? (k + " • " + trackData.subtitle) : k
                    }
                    return trackData.subtitle || trackData.artist || ""
                }
                font.pixelSize: Theme.fontSizeExtraSmall
                color: Theme.secondaryColor
                truncationMode: TruncationMode.Fade
            }
        }

        Row {
            id: rightCol
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.paddingSmall

            Icon {
                anchors.verticalCenter: parent.verticalCenter
                width: Theme.iconSizeExtraSmall
                height: Theme.iconSizeExtraSmall
                source: "image://theme/icon-s-favorite"
                color: Theme.highlightColor
                visible: !!(trackData.videoId && app.isFavorite(trackData.videoId))
            }

            Icon {
                anchors.verticalCenter: parent.verticalCenter
                width: Theme.iconSizeExtraSmall
                height: Theme.iconSizeExtraSmall
                source: "image://theme/icon-s-cloud-download"
                color: Theme.secondaryHighlightColor
                visible: !!(trackData.videoId && (app.isOffline(trackData.videoId) || trackData.isOffline))
            }

            Label {
                anchors.verticalCenter: parent.verticalCenter
                text: trackData.duration || ""
                font.pixelSize: Theme.fontSizeExtraSmall
                color: Theme.secondaryColor
                visible: text !== ""
            }
        }
    }
}
