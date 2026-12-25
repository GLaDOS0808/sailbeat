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
                text: "Library & Favorites"
                onClicked: pageStack.push(Qt.resolvedUrl("LibraryPage.qml"))
            }
            MenuItem {
                text: "Refresh Home"
                onClicked: page.loadHome()
            }
            MenuItem {
                text: "Search YouTube Music"
                onClicked: pageStack.push(Qt.resolvedUrl("SearchPage.qml"))
            }
        }

        Column {
            id: mainCol
            width: parent.width
            spacing: Theme.paddingMedium

            PageHeader {
                title: "SailBeat"
                description: "YouTube Music"
            }

            // Quick Search Entry Button
            BackgroundItem {
                width: parent.width - 2 * Theme.horizontalPageMargin
                height: Theme.itemSizeSmall
                anchors.horizontalCenter: parent.horizontalCenter
                onClicked: pageStack.push(Qt.resolvedUrl("SearchPage.qml"))

                Rectangle {
                    anchors.fill: parent
                    radius: Theme.paddingSmall
                    color: Theme.rgba(Theme.highlightBackgroundColor, 0.14)
                    border.color: Theme.rgba(Theme.highlightColor, 0.28)
                    border.width: 1
                }

                Row {
                    anchors.fill: parent
                    anchors.leftMargin: Theme.paddingMedium
                    anchors.rightMargin: Theme.paddingMedium
                    spacing: Theme.paddingMedium

                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        source: "image://theme/icon-m-search"
                        color: Theme.highlightColor
                    }

                    Label {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Search songs, albums, artists, playlists..."
                        color: Theme.secondaryColor
                        font.pixelSize: Theme.fontSizeSmall
                    }
                }
            }

            // Quick Navigation Row (Favorites / History / Queue)
            Row {
                width: parent.width - 2 * Theme.horizontalPageMargin
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: Theme.paddingMedium

                Button {
                    width: (parent.width - 2 * Theme.paddingMedium) / 3
                    text: page.favCount > 0 ? ("Favorites (" + page.favCount + ")") : "Favorites"
                    onClicked: pageStack.push(Qt.resolvedUrl("LibraryPage.qml"), { "initialTab": 0 })
                }
                Button {
                    width: (parent.width - 2 * Theme.paddingMedium) / 3
                    text: "Recent"
                    onClicked: pageStack.push(Qt.resolvedUrl("LibraryPage.qml"), { "initialTab": 1 })
                }
                Button {
                    width: (parent.width - 2 * Theme.paddingMedium) / 3
                    text: app.queue.length > 0 ? ("Queue (" + app.queue.length + ")") : "Queue"
                    onClicked: pageStack.push(Qt.resolvedUrl("QueuePage.qml"))
                }
            }

            // Recently Played horizontal shelf (if any)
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
                }
            }

            // Busy Indicator while Home loads
            Item {
                width: parent.width
                height: Theme.itemSizeExtraLarge
                visible: page.loadingHome && page.shelves.length === 0

                BusyIndicator {
                    anchors.centerIn: parent
                    size: BusyIndicatorSize.Large
                    running: page.loadingHome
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
