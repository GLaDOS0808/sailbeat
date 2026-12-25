import QtQuick 2.6
import Sailfish.Silica 1.0
import "../components"

Page {
    id: page
    objectName: "MainPage"
    allowedOrientations: Orientation.All

    property var shelves: []
    property bool loadingHome: false
    property var recentTracks: []
    property int favCount: 0

    function loadHome() {
        if (!app.backendReady) return
        loadingHome = true
        py.call("bridge.get_home", [], function(res) {
            shelves = res || []
            loadingHome = false
        }, function(err) {
            loadingHome = false
            app.showToast("Could not load Home feed")
        })
    }

    function loadQuickLibrary() {
        if (!app.backendReady) return
        py.call("bridge.get_library", [], function(lib) {
            recentTracks = (lib && lib.history) ? lib.history.slice(0, 8) : []
            favCount = (lib && lib.favorites) ? lib.favorites.length : 0
            if (lib && lib.cacheStats) app.cacheStats = lib.cacheStats
        })
    }

    onStatusChanged: {
        // Attach SearchPage to the right so users can swipe left from Home to search
        if (status === PageStatus.Active && pageStack.nextPage(page) === null) {
            pageStack.pushAttached(Qt.resolvedUrl("SearchPage.qml"))
        }
    }

    Connections {
        target: app
        onBackendReadyChanged: {
            if (app.backendReady) {
                page.loadHome()
                page.loadQuickLibrary()
            }
        }
        onLibraryVersionChanged: page.loadQuickLibrary()
    }

    Component.onCompleted: {
        if (app.backendReady) {
            loadHome()
            loadQuickLibrary()
        }
    }

    SilicaFlickable {
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: miniPlayer.top
        clip: true
        contentHeight: mainCol.height + Theme.paddingLarge

        PullDownMenu {
            MenuItem {
                text: "Settings"
                onClicked: pageStack.push(Qt.resolvedUrl("SettingsPage.qml"))
            }
            MenuItem {
                text: "Refresh"
                onClicked: page.loadHome()
            }
            MenuItem {
                text: "Library"
                onClicked: pageStack.push(Qt.resolvedUrl("LibraryPage.qml"))
            }
            MenuItem {
                text: "Search"
                onClicked: {
                    if (pageStack.nextPage(page) && pageStack.nextPage(page).objectName === "SearchPage") {
                        pageStack.navigateForward()
                    } else {
                        pageStack.push(Qt.resolvedUrl("SearchPage.qml"))
                    }
                }
            }
        }

        Column {
            id: mainCol
            width: parent.width
            spacing: Theme.paddingSmall

            PageHeader {
                title: "SailBeat"
                description: "YouTube Music"
            }

            // Native Silica Navigation Rows (primaryColor at rest -> highlightColor on press)
            BackgroundItem {
                id: favRow
                width: parent.width
                height: Theme.itemSizeSmall
                onClicked: pageStack.push(Qt.resolvedUrl("LibraryPage.qml"), { "initialTab": 0 })

                Row {
                    anchors.fill: parent
                    anchors.leftMargin: Theme.horizontalPageMargin
                    anchors.rightMargin: Theme.horizontalPageMargin
                    spacing: Theme.paddingMedium

                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        source: "image://theme/icon-m-favorite"
                        color: favRow.highlighted ? Theme.highlightColor : Theme.primaryColor
                    }

                    Label {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - Theme.iconSizeMedium - favCountLbl.implicitWidth - 2 * Theme.paddingMedium
                        text: "Favorites"
                        color: favRow.highlighted ? Theme.highlightColor : Theme.primaryColor
                        truncationMode: TruncationMode.Fade
                    }

                    Label {
                        id: favCountLbl
                        anchors.verticalCenter: parent.verticalCenter
                        text: page.favCount > 0 ? ("" + page.favCount) : ""
                        font.pixelSize: Theme.fontSizeSmall
                        color: favRow.highlighted ? Theme.secondaryHighlightColor : Theme.secondaryColor
                    }
                }
            }

            BackgroundItem {
                id: queueRow
                width: parent.width
                height: Theme.itemSizeSmall
                visible: app.queue.length > 0
                onClicked: pageStack.push(Qt.resolvedUrl("QueuePage.qml"))

                Row {
                    anchors.fill: parent
                    anchors.leftMargin: Theme.horizontalPageMargin
                    anchors.rightMargin: Theme.horizontalPageMargin
                    spacing: Theme.paddingMedium

                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        source: "image://theme/icon-m-media-playlists"
                        color: queueRow.highlighted ? Theme.highlightColor : Theme.primaryColor
                    }

                    Label {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - Theme.iconSizeMedium - queueCountLbl.implicitWidth - 2 * Theme.paddingMedium
                        text: "Up Next"
                        color: queueRow.highlighted ? Theme.highlightColor : Theme.primaryColor
                        truncationMode: TruncationMode.Fade
                    }

                    Label {
                        id: queueCountLbl
                        anchors.verticalCenter: parent.verticalCenter
                        text: "" + app.queue.length
                        font.pixelSize: Theme.fontSizeSmall
                        color: queueRow.highlighted ? Theme.secondaryHighlightColor : Theme.secondaryColor
                    }
                }
            }

            // Recently Played horizontal shelf
            Column {
                width: parent.width
                visible: page.recentTracks.length > 0
                spacing: Theme.paddingSmall

                SectionHeader {
                    text: "Recently played"
                }

                SilicaListView {
                    width: parent.width
                    height: Theme.itemSizeHuge * 1.35 + Theme.fontSizeSmall * 3.1
                    orientation: ListView.Horizontal
                    clip: true
                    spacing: Theme.paddingSmall
                    header: Item { width: Theme.horizontalPageMargin - Theme.paddingSmall; height: 1 }
                    footer: Item { width: Theme.horizontalPageMargin; height: 1 }
                    model: page.recentTracks
                    delegate: AlbumCard {
                        cardData: modelData
                    }

                    HorizontalScrollDecorator {}
                }
            }

            // YouTube Music Home / Explore Shelves
            Repeater {
                model: page.shelves
                delegate: Column {
                    width: mainCol.width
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

                        HorizontalScrollDecorator {}
                    }
                }
            }
        }

        VerticalScrollDecorator {}
    }

    PageBusyIndicator {
        running: page.loadingHome && page.shelves.length === 0
    }

    MiniPlayer {
        id: miniPlayer
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
    }
}
