import QtQuick 2.6
import Sailfish.Silica 1.0
import "../components"

Page {
    id: page
    objectName: "LibraryPage"
    allowedOrientations: Orientation.All

    property int initialTab: 0
    property int activeTab: initialTab
    property var favorites: []
    property var history: []

    function refresh() {
        py.call("bridge.get_library", [], function(lib) {
            favorites = (lib && lib.favorites) ? lib.favorites : []
            history = (lib && lib.history) ? lib.history : []
            if (lib && lib.cacheStats) app.cacheStats = lib.cacheStats
        })
    }

    Connections {
        target: app
        onLibraryVersionChanged: page.refresh()
    }

    Component.onCompleted: refresh()

    SilicaListView {
        id: listView
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: miniPlayer.top
        clip: true
        model: page.activeTab === 0 ? page.favorites : page.history

        PullDownMenu {
            MenuItem {
                text: "Shuffle favorites"
                visible: page.activeTab === 0 && page.favorites.length > 0
                onClicked: {
                    var list = page.favorites.slice()
                    for (var i = list.length - 1; i > 0; i--) {
                        var j = Math.floor(Math.random() * (i + 1))
                        var tmp = list[i]
                        list[i] = list[j]
                        list[j] = tmp
                    }
                    app.playTrack(list[0], list, false)
                }
            }
            MenuItem {
                text: "Play all"
                visible: (page.activeTab === 0 ? page.favorites : page.history).length > 0
                onClicked: {
                    var src = page.activeTab === 0 ? page.favorites : page.history
                    app.playTrack(src[0], src, false)
                }
            }
        }

        header: Column {
            width: listView.width
            spacing: Theme.paddingMedium

            PageHeader {
                title: "Library"
                description: app.cacheStats.offlineCount + " offline (" + app.cacheStats.offlineMB + " MB)"
            }

            Row {
                width: parent.width - 2 * Theme.horizontalPageMargin
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: Theme.paddingMedium

                Button {
                    width: (parent.width - Theme.paddingMedium) / 2
                    text: "Favorites (" + page.favorites.length + ")"
                    highlighted: page.activeTab === 0
                    onClicked: page.activeTab = 0
                }
                Button {
                    width: (parent.width - Theme.paddingMedium) / 2
                    text: "Recent (" + page.history.length + ")"
                    highlighted: page.activeTab === 1
                    onClicked: page.activeTab = 1
                }
            }

            Item { width: 1; height: Theme.paddingSmall }
        }

        delegate: TrackItem {
            width: listView.width
            trackData: modelData
            onPlayClicked: {
                var list = page.activeTab === 0 ? page.favorites : page.history
                app.playTrack(modelData, list, false)
            }
            onOpenDetailClicked: app.openBrowseDetail(modelData)
        }

        ViewPlaceholder {
            enabled: (page.activeTab === 0 ? page.favorites : page.history).length === 0
            text: page.activeTab === 0 ? "No favorites yet" : "No play history yet"
            hintText: page.activeTab === 0
                ? "Favorite tracks to save them here and play offline"
                : "Tracks you play will show up here"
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
