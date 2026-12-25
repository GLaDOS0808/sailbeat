import QtQuick 2.6
import Sailfish.Silica 1.0
import "../components"

Page {
    id: page
    objectName: "BrowseDetailPage"
    allowedOrientations: Orientation.All

    property string browseId: ""
    property string initialTitle: ""
    property string initialThumb: ""
    property string initialKind: "album"

    property bool loading: true
    property bool descriptionExpanded: false
    property var detail: ({
        "title": initialTitle,
        "artist": "",
        "artistId": "",
        "subtitle": "",
        "description": "",
        "thumb": initialThumb,
        "tracks": [],
        "shelves": []
    })

    function loadDetail() {
        loading = true
        descriptionExpanded = false
        py.call("bridge.get_browse_detail", [browseId], function(res) {
            if (res) detail = res
            loading = false
        }, function(err) {
            loading = false
            app.showToast("Failed to load details")
        })
    }

    function playAll(shuffle) {
        var tracks = detail.tracks || []
        if (tracks.length === 0) return
        var list = tracks.slice()
        if (shuffle) {
            for (var i = list.length - 1; i > 0; i--) {
                var j = Math.floor(Math.random() * (i + 1))
                var tmp = list[i]
                list[i] = list[j]
                list[j] = tmp
            }
        }
        app.playTrack(list[0], list, false)
    }

    Component.onCompleted: loadDetail()

    SilicaFlickable {
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: miniPlayer.top
        clip: true
        contentHeight: bodyCol.height + Theme.paddingLarge

        PullDownMenu {
            MenuItem {
                text: "Refresh"
                onClicked: page.loadDetail()
            }
            MenuItem {
                visible: page.initialKind === "album" && !!(page.detail.artistId || app.hasValidArtist(page.detail.artist))
                text: "Go to artist"
                onClicked: app.openArtist(page.detail.artistId || "", page.detail.artist || "", "")
            }
            MenuItem {
                visible: (page.detail.tracks || []).length > 0
                text: "Shuffle play"
                onClicked: page.playAll(true)
            }
        }

        Column {
            id: bodyCol
            width: parent.width
            spacing: Theme.paddingMedium

            PageHeader {
                title: page.detail.title || page.initialTitle
                description: page.initialKind.charAt(0).toUpperCase() + page.initialKind.slice(1)
            }

            // Artwork + Metadata Hero
            Flow {
                width: parent.width - 2 * Theme.horizontalPageMargin
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: Theme.paddingLarge

                Item {
                    width: page.isLandscape ? Theme.itemSizeHuge * 1.5 : Math.min(parent.width * 0.42, Theme.itemSizeHuge * 1.6)
                    height: width

                    Rectangle {
                        anchors.fill: parent
                        radius: page.initialKind === "artist" ? width / 2 : 10
                        color: Theme.rgba(Theme.highlightBackgroundColor, 0.22)
                    }

                    Image {
                        anchors.fill: parent
                        source: page.detail.thumb || page.initialThumb || ""
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                    }
                }

                Column {
                    width: Math.max(Theme.itemSizeHuge * 1.5, parent.width - (page.isLandscape ? Theme.itemSizeHuge * 1.5 : Math.min(parent.width * 0.42, Theme.itemSizeHuge * 1.6)) - Theme.paddingLarge)
                    spacing: Theme.paddingSmall

                    Label {
                        width: parent.width
                        text: page.detail.title || page.initialTitle
                        font.pixelSize: Theme.fontSizeLarge
                        color: Theme.primaryColor
                        wrapMode: Text.Wrap
                    }

                    BackgroundItem {
                        id: albumArtistLink
                        width: parent.width
                        height: Math.max(Theme.itemSizeExtraSmall * 0.75, albumArtistRow.height + Theme.paddingSmall)
                        visible: page.initialKind === "album" && !!(page.detail.artistId || app.hasValidArtist(page.detail.artist))
                        onClicked: app.openArtist(page.detail.artistId || "", page.detail.artist || "", "")

                        Row {
                            id: albumArtistRow
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width
                            spacing: Theme.paddingSmall

                            Label {
                                anchors.verticalCenter: parent.verticalCenter
                                width: Math.min(implicitWidth, parent.width - Theme.iconSizeSmall - Theme.paddingSmall)
                                text: page.detail.artist || "Artist"
                                font.pixelSize: Theme.fontSizeMedium
                                color: albumArtistLink.highlighted ? Theme.primaryColor : Theme.highlightColor
                                maximumLineCount: 1
                                elide: Text.ElideRight
                            }

                            Icon {
                                anchors.verticalCenter: parent.verticalCenter
                                width: Theme.iconSizeExtraSmall
                                height: Theme.iconSizeExtraSmall
                                source: "image://theme/icon-s-right"
                                color: albumArtistLink.highlighted ? Theme.primaryColor : Theme.highlightColor
                            }
                        }
                    }

                    Label {
                        width: parent.width
                        text: page.detail.subtitle || ""
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.secondaryColor
                        wrapMode: Text.Wrap
                        visible: text !== ""
                    }

                    Row {
                        spacing: Theme.paddingMedium
                        visible: (page.detail.tracks || []).length > 0

                        Button {
                            preferredWidth: Theme.buttonWidthSmall
                            text: "Play"
                            onClicked: page.playAll(false)
                        }
                        Button {
                            preferredWidth: Theme.buttonWidthSmall
                            text: "Shuffle"
                            onClicked: page.playAll(true)
                        }
                    }
                }
            }

            // Expandable Artist / Album / Playlist Description
            BackgroundItem {
                id: descItem
                width: parent.width
                visible: (page.detail.description || "") !== ""
                height: descCol.height + 2 * Theme.paddingSmall
                enabled: descLabel.truncated || page.descriptionExpanded
                onClicked: page.descriptionExpanded = !page.descriptionExpanded

                Column {
                    id: descCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.leftMargin: Theme.horizontalPageMargin
                    anchors.rightMargin: Theme.horizontalPageMargin
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Theme.paddingSmall / 2

                    Label {
                        id: descLabel
                        width: parent.width
                        text: page.detail.description || ""
                        font.pixelSize: Theme.fontSizeExtraSmall
                        color: descItem.highlighted ? Theme.highlightColor : Theme.secondaryColor
                        wrapMode: Text.Wrap
                        maximumLineCount: page.descriptionExpanded ? 1000 : 3
                        elide: page.descriptionExpanded ? Text.ElideNone : Text.ElideRight
                    }

                    Label {
                        visible: descLabel.truncated || page.descriptionExpanded
                        text: page.descriptionExpanded ? "Show less" : "Show more"
                        font.pixelSize: Theme.fontSizeExtraSmall
                        color: Theme.highlightColor
                    }
                }
            }

            Item {
                width: parent.width
                height: Theme.itemSizeExtraLarge
                visible: page.loading

                BusyIndicator {
                    anchors.centerIn: parent
                    size: BusyIndicatorSize.Large
                    running: page.loading
                }
            }

            // Track List
            Column {
                width: parent.width
                visible: (page.detail.tracks || []).length > 0

                SectionHeader {
                    text: page.initialKind === "artist" ? "Top songs" : ("Tracks (" + (page.detail.tracks || []).length + ")")
                }

                Repeater {
                    model: page.detail.tracks || []
                    delegate: TrackItem {
                        width: bodyCol.width
                        trackData: modelData
                        onPlayClicked: app.playTrack(modelData, page.detail.tracks, false)
                        onOpenDetailClicked: app.openBrowseDetail(modelData)
                    }
                }
            }

            // Additional Shelves (Albums / Singles / Related on Artist pages)
            Repeater {
                model: page.detail.shelves || []
                delegate: Column {
                    width: bodyCol.width
                    spacing: Theme.paddingSmall

                    SectionHeader {
                        text: modelData.title || ""
                    }

                    SilicaListView {
                        width: parent.width
                        height: Theme.itemSizeHuge * 1.35 + Theme.fontSizeSmall * 3.1
                        orientation: ListView.Horizontal
                        clip: true
                        spacing: Theme.paddingSmall
                        header: Item { width: Theme.horizontalPageMargin - Theme.paddingSmall; height: 1 }
                        footer: Item { width: Theme.horizontalPageMargin; height: 1 }
                        model: modelData.items || []
                        delegate: AlbumCard {
                            cardData: modelData
                        }
                    }
                }
            }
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
