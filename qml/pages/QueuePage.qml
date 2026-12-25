import QtQuick 2.6
import Sailfish.Silica 1.0
import "../components"

Page {
    id: page
    objectName: "QueuePage"
    allowedOrientations: Orientation.All

    SilicaListView {
        id: listView
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: miniPlayer.top
        clip: true
        model: app.queue

        PullDownMenu {
            MenuItem {
                text: "Clear up next"
                enabled: app.queue.length > 1
                onClicked: app.clearQueue()
            }
            MenuItem {
                text: "Extend with Radio"
                enabled: app.currentTrack !== null
                onClicked: {
                    app._populateRadio(app.currentTrack.videoId)
                    app.showToast("Loading radio recommendations...")
                }
            }
        }

        header: PageHeader {
            title: "Up Next"
            description: app.queue.length + " track" + (app.queue.length === 1 ? "" : "s")
        }

        delegate: ListItem {
            id: qItem
            property bool isNow: index === app.queueIndex
            contentHeight: Theme.itemSizeMedium
            highlighted: down || isNow

            onClicked: app.playQueueAt(index)

            menu: ContextMenu {
                MenuItem {
                    text: "Remove from queue"
                    onClicked: app.removeFromQueue(index)
                }
                MenuItem {
                    text: "Start radio"
                    onClicked: app.startRadioFor(modelData)
                }
                MenuItem {
                    text: app.isFavorite(modelData.videoId) ? "Remove favorite" : "Favorite & cache offline"
                    onClicked: app.toggleFavorite(modelData)
                }
                MenuItem {
                    visible: !!(modelData && (modelData.artistId || app.hasValidArtist(modelData.artist)))
                    text: "Go to artist"
                    onClicked: app.openArtist(modelData.artistId || "", modelData.artist || "", "")
                }
                MenuItem {
                    visible: !!(modelData && modelData.albumId)
                    text: "Go to album"
                    onClicked: app.openBrowseDetail({
                        "browseId": modelData.albumId,
                        "title": modelData.album || "Album",
                        "thumb": modelData.thumb || "",
                        "kind": "album"
                    })
                }
            }

            Row {
                anchors.fill: parent
                anchors.leftMargin: Theme.horizontalPageMargin
                anchors.rightMargin: Theme.horizontalPageMargin
                spacing: Theme.paddingMedium

                Item {
                    width: Theme.itemSizeSmall
                    height: Theme.itemSizeSmall
                    anchors.verticalCenter: parent.verticalCenter

                    Rectangle {
                        anchors.fill: parent
                        radius: 6
                        color: Theme.rgba(Theme.highlightBackgroundColor, 0.2)
                    }

                    Image {
                        anchors.fill: parent
                        source: modelData.thumb || ""
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                    }
                }

                Column {
                    width: parent.width - Theme.itemSizeSmall - durLbl.width - 2 * Theme.paddingMedium
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 2

                    Label {
                        width: parent.width
                        text: modelData.title || ""
                        font.pixelSize: Theme.fontSizeMedium
                        color: qItem.isNow ? Theme.highlightColor : Theme.primaryColor
                        truncationMode: TruncationMode.Fade
                    }

                    Label {
                        width: parent.width
                        text: modelData.artist || ""
                        font.pixelSize: Theme.fontSizeExtraSmall
                        color: Theme.secondaryColor
                        truncationMode: TruncationMode.Fade
                    }
                }

                Label {
                    id: durLbl
                    anchors.verticalCenter: parent.verticalCenter
                    text: modelData.duration || ""
                    font.pixelSize: Theme.fontSizeExtraSmall
                    color: Theme.secondaryColor
                }
            }
        }

        ViewPlaceholder {
            enabled: app.queue.length === 0
            text: "Queue is empty"
            hintText: "Search and tap any track to start listening"
        }

        VerticalScrollDecorator {}
    }

    MiniPlayer {
        id: miniPlayer
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
    }
}
