import QtQuick 2.6
import Sailfish.Silica 1.0
import "../components"

Page {
    id: page
    objectName: "ItemActionsPage"
    allowedOrientations: Orientation.All

    property var itemData: ({})
    readonly property string itemKind: (itemData && itemData.kind) ? itemData.kind : "song"
    readonly property bool isSong: itemKind === "song"
    readonly property bool isArtist: itemKind === "artist"
    readonly property bool isAlbum: itemKind === "album"
    readonly property bool isPlaylist: itemKind === "playlist"
    readonly property bool canGoArtist: !isArtist && !!(itemData && (itemData.artistId || app.hasValidArtist(itemData.artist)))
    readonly property bool canGoAlbum: isSong && !!(itemData && itemData.albumId)

    SilicaFlickable {
        anchors.fill: parent
        contentHeight: col.height + Theme.paddingLarge

        Column {
            id: col
            width: parent.width
            spacing: Theme.paddingSmall

            PageHeader {
                title: itemKind.charAt(0).toUpperCase() + itemKind.slice(1)
            }

            // Item Preview Header
            Row {
                width: parent.width - 2 * Theme.horizontalPageMargin
                x: Theme.horizontalPageMargin
                spacing: Theme.paddingMedium

                Item {
                    width: Theme.itemSizeLarge
                    height: Theme.itemSizeLarge
                    anchors.verticalCenter: parent.verticalCenter

                    Rectangle {
                        anchors.fill: parent
                        radius: page.isArtist ? width / 2 : 8
                        color: Theme.rgba(Theme.highlightBackgroundColor, 0.22)
                    }

                    Image {
                        anchors.fill: parent
                        source: (page.itemData && page.itemData.thumb) ? page.itemData.thumb : ""
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                    }
                }

                Column {
                    width: parent.width - Theme.itemSizeLarge - Theme.paddingMedium
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 4

                    TextMetrics {
                        id: iaTitleMetrics
                        font: iaTitleLbl.font
                        text: iaTitleLbl.text
                    }

                    Row {
                        width: parent.width
                        spacing: Theme.paddingSmall

                        Label {
                            id: iaTitleLbl
                            width: Math.min(Math.ceil(iaTitleMetrics.advanceWidth) + 2, parent.width - (iaExplicit.visible ? iaExplicit.width + Theme.paddingSmall : 0))
                            text: (page.itemData && page.itemData.title) ? page.itemData.title : ""
                            font.pixelSize: Theme.fontSizeLarge
                            color: Theme.primaryColor
                            wrapMode: Text.Wrap
                            maximumLineCount: 2
                            elide: Text.ElideRight
                        }

                        ExplicitBadge {
                            id: iaExplicit
                            visible: !!(page.itemData && page.itemData.isExplicit)
                            anchors.verticalCenter: iaTitleLbl.verticalCenter
                            badgeSize: Math.round(Theme.fontSizeSmall * 1.05)
                        }
                    }

                    Label {
                        width: parent.width
                        text: (page.itemData && (page.itemData.subtitle || page.itemData.artist)) ? (page.itemData.subtitle || page.itemData.artist) : ""
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.secondaryColor
                        maximumLineCount: 1
                        elide: Text.ElideRight
                        visible: text !== ""
                    }
                }
            }

            SectionHeader {
                text: "Actions"
            }

            // Song Actions
            BackgroundItem {
                visible: page.isSong
                width: parent.width
                height: Theme.itemSizeMedium
                onClicked: {
                    pageStack.pop()
                    app.playTrack(page.itemData, [page.itemData], true)
                }
                Label {
                    anchors.verticalCenter: parent.verticalCenter
                    x: Theme.horizontalPageMargin
                    text: "Play now"
                    color: parent.highlighted ? Theme.highlightColor : Theme.primaryColor
                }
            }

            BackgroundItem {
                visible: page.isSong
                width: parent.width
                height: Theme.itemSizeMedium
                onClicked: {
                    pageStack.pop()
                    app.playNextInQueue(page.itemData)
                }
                Label {
                    anchors.verticalCenter: parent.verticalCenter
                    x: Theme.horizontalPageMargin
                    text: "Play next"
                    color: parent.highlighted ? Theme.highlightColor : Theme.primaryColor
                }
            }

            BackgroundItem {
                visible: page.isSong
                width: parent.width
                height: Theme.itemSizeMedium
                onClicked: {
                    pageStack.pop()
                    app.addToQueue(page.itemData)
                }
                Label {
                    anchors.verticalCenter: parent.verticalCenter
                    x: Theme.horizontalPageMargin
                    text: "Add to queue"
                    color: parent.highlighted ? Theme.highlightColor : Theme.primaryColor
                }
            }

            BackgroundItem {
                visible: page.isSong
                width: parent.width
                height: Theme.itemSizeMedium
                onClicked: {
                    pageStack.pop()
                    app.startRadioFor(page.itemData)
                }
                Label {
                    anchors.verticalCenter: parent.verticalCenter
                    x: Theme.horizontalPageMargin
                    text: "Start radio"
                    color: parent.highlighted ? Theme.highlightColor : Theme.primaryColor
                }
            }

            BackgroundItem {
                visible: page.isSong
                width: parent.width
                height: Theme.itemSizeMedium
                onClicked: {
                    pageStack.pop()
                    app.toggleFavorite(page.itemData)
                }
                Label {
                    anchors.verticalCenter: parent.verticalCenter
                    x: Theme.horizontalPageMargin
                    text: (page.itemData && app.isFavorite(page.itemData.videoId)) ? "Remove favorite" : "Favorite & cache offline"
                    color: parent.highlighted ? Theme.highlightColor : Theme.primaryColor
                }
            }

            // Album / Playlist / Artist Actions
            BackgroundItem {
                visible: !page.isSong
                width: parent.width
                height: Theme.itemSizeMedium
                onClicked: {
                    var target = page.itemData
                    pageStack.pop(null, PageStackAction.Immediate)
                    app.openBrowseDetail(target)
                }
                Label {
                    anchors.verticalCenter: parent.verticalCenter
                    x: Theme.horizontalPageMargin
                    text: page.isArtist ? "Open artist" : (page.isAlbum ? "Open album" : "Open playlist")
                    color: parent.highlighted ? Theme.highlightColor : Theme.primaryColor
                }
            }

            BackgroundItem {
                visible: !page.isSong
                width: parent.width
                height: Theme.itemSizeMedium
                onClicked: {
                    pageStack.pop()
                    app.playBrowseCollection(page.itemData, false)
                }
                Label {
                    anchors.verticalCenter: parent.verticalCenter
                    x: Theme.horizontalPageMargin
                    text: page.isArtist ? "Play top songs" : "Play all"
                    color: parent.highlighted ? Theme.highlightColor : Theme.primaryColor
                }
            }

            BackgroundItem {
                visible: !page.isSong
                width: parent.width
                height: Theme.itemSizeMedium
                onClicked: {
                    pageStack.pop()
                    app.playBrowseCollection(page.itemData, true)
                }
                Label {
                    anchors.verticalCenter: parent.verticalCenter
                    x: Theme.horizontalPageMargin
                    text: page.isArtist ? "Shuffle top songs" : "Shuffle play"
                    color: parent.highlighted ? Theme.highlightColor : Theme.primaryColor
                }
            }

            BackgroundItem {
                visible: page.isAlbum || page.isPlaylist
                width: parent.width
                height: Theme.itemSizeMedium
                onClicked: {
                    pageStack.pop()
                    app.queueBrowseCollection(page.itemData)
                }
                Label {
                    anchors.verticalCenter: parent.verticalCenter
                    x: Theme.horizontalPageMargin
                    text: "Add all to queue"
                    color: parent.highlighted ? Theme.highlightColor : Theme.primaryColor
                }
            }

            // Navigation Actions
            BackgroundItem {
                visible: page.canGoArtist
                width: parent.width
                height: Theme.itemSizeMedium
                onClicked: {
                    var aid = page.itemData.artistId || ""
                    var aname = page.itemData.artist || ""
                    pageStack.pop(null, PageStackAction.Immediate)
                    app.openArtist(aid, aname, "")
                }
                Label {
                    anchors.verticalCenter: parent.verticalCenter
                    x: Theme.horizontalPageMargin
                    text: "Go to artist"
                    color: parent.highlighted ? Theme.highlightColor : Theme.primaryColor
                }
            }

            BackgroundItem {
                visible: page.canGoAlbum
                width: parent.width
                height: Theme.itemSizeMedium
                onClicked: {
                    var alb = {
                        "browseId": page.itemData.albumId,
                        "title": page.itemData.album || "Album",
                        "thumb": page.itemData.thumb || "",
                        "kind": "album"
                    }
                    pageStack.pop(null, PageStackAction.Immediate)
                    app.openBrowseDetail(alb)
                }
                Label {
                    anchors.verticalCenter: parent.verticalCenter
                    x: Theme.horizontalPageMargin
                    text: "Go to album"
                    color: parent.highlighted ? Theme.highlightColor : Theme.primaryColor
                }
            }
        }

        VerticalScrollDecorator {}
    }
}
