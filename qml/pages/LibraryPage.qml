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
    readonly property var currentList: page.activeTab === 0 ? page.favorites : page.history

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
        model: page.currentList

        // Jolla guideline: hide PullDownMenu completely when it has no available actions
        PullDownMenu {
            visible: page.currentList.length > 0

            MenuItem {
                text: "Shuffle favorites"
                visible: page.activeTab === 0 && page.favorites.length > 1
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
                visible: page.currentList.length > 0
                onClicked: app.playTrack(page.currentList[0], page.currentList, false)
            }
        }

        header: Column {
            width: listView.width
            spacing: 0

            PageHeader {
                title: "Library"
                description: app.cacheStats.offlineCount + " offline (" + app.cacheStats.offlineMB + " MB)"
            }

            ComboBox {
                width: parent.width
                label: "Show"
                currentIndex: page.activeTab
                menu: ContextMenu {
                    MenuItem {
                        text: "Favorites (" + page.favorites.length + ")"
                        onClicked: page.activeTab = 0
                    }
                    MenuItem {
                        text: "Recently played (" + page.history.length + ")"
                        onClicked: page.activeTab = 1
                    }
                }
            }
        }

        delegate: TrackItem {
            width: listView.width
            trackData: modelData
            onPlayClicked: app.playTrack(modelData, page.currentList, false)
            onOpenDetailClicked: app.openBrowseDetail(modelData)
        }

        ViewPlaceholder {
            enabled: page.currentList.length === 0
            text: page.activeTab === 0 ? "No favorites yet" : "No play history yet"
            hintText: page.activeTab === 0
                ? "Press and hold any song to save it offline"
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
