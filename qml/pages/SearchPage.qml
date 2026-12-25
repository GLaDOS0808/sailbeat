import QtQuick 2.6
import Sailfish.Silica 1.0
import "../components"

Page {
    id: page
    objectName: "SearchPage"
    allowedOrientations: Orientation.All

    property string currentFilter: "all"
    property var results: []
    property var suggestions: []
    property bool searching: false
    property bool showSuggestions: false
    property bool suppressSuggestions: false
    property bool hasSearched: false

    function runSearch(q) {
        var query = (q !== undefined ? q : searchField.text).trim()
        if (!query) return
        suppressSuggestions = true
        searchField.text = query
        suppressSuggestions = false
        searchField.focus = false
        showSuggestions = false
        hasSearched = true
        searching = true
        results = []
        py.call("bridge.search", [query, currentFilter], function(res) {
            results = res || []
            searching = false
        }, function(err) {
            searching = false
            app.showToast("Search failed")
        })
    }

    function setFilter(f) {
        if (currentFilter === f) return
        currentFilter = f
        if (searchField.text.trim() !== "") {
            runSearch(searchField.text)
        }
    }

    Timer {
        id: sugTimer
        interval: 280
        onTriggered: {
            var q = searchField.text.trim()
            if (q.length < 2 || !page.showSuggestions) {
                page.suggestions = []
                return
            }
            py.call("bridge.get_suggestions", [q], function(res) {
                if (page.showSuggestions) {
                    page.suggestions = res || []
                }
            })
        }
    }

    Component.onCompleted: searchField.forceActiveFocus()

    // Fixed Search Header + Filter Pills
    Column {
        id: topBar
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: Theme.paddingSmall

        PageHeader {
            title: "Search"
        }

        SearchField {
            id: searchField
            width: parent.width
            placeholderText: "Songs, albums, artists, playlists..."
            EnterKey.iconSource: "image://theme/icon-m-search"
            EnterKey.onClicked: page.runSearch(text)
            onTextChanged: {
                if (page.suppressSuggestions) return
                if (text.trim().length > 0) {
                    page.showSuggestions = true
                    sugTimer.restart()
                } else {
                    page.showSuggestions = false
                    page.suggestions = []
                }
            }
        }

        // Filter Pills
        SilicaFlickable {
            width: parent.width
            height: filterRow.height + Theme.paddingSmall
            contentWidth: filterRow.width + 2 * Theme.horizontalPageMargin
            clip: true

            Row {
                id: filterRow
                x: Theme.horizontalPageMargin
                spacing: Theme.paddingSmall

                Repeater {
                    model: [
                        { "id": "all", "label": "All" },
                        { "id": "songs", "label": "Songs" },
                        { "id": "albums", "label": "Albums" },
                        { "id": "artists", "label": "Artists" },
                        { "id": "playlists", "label": "Playlists" }
                    ]
                    delegate: BackgroundItem {
                        width: pillLabel.implicitWidth + 2 * Theme.paddingLarge
                        height: Theme.itemSizeExtraSmall
                        onClicked: page.setFilter(modelData.id)

                        Rectangle {
                            anchors.fill: parent
                            radius: height / 2
                            color: page.currentFilter === modelData.id
                                ? Theme.rgba(Theme.highlightBackgroundColor, 0.55)
                                : Theme.rgba(Theme.highlightBackgroundColor, 0.14)
                            border.color: page.currentFilter === modelData.id
                                ? Theme.highlightColor
                                : Theme.rgba(Theme.primaryColor, 0.2)
                            border.width: 1
                        }

                        Label {
                            id: pillLabel
                            anchors.centerIn: parent
                            text: modelData.label
                            font.pixelSize: Theme.fontSizeSmall
                            color: page.currentFilter === modelData.id ? Theme.primaryColor : Theme.secondaryColor
                        }
                    }
                }
            }
        }
    }

    // Results ListView (direct TrackItem delegate — no Loader height bugs!)
    SilicaListView {
        id: resultsView
        anchors.top: topBar.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: miniPlayer.top
        clip: true
        visible: !page.showSuggestions || page.suggestions.length === 0
        model: page.results

        delegate: TrackItem {
            width: resultsView.width
            trackData: modelData
            onPlayClicked: app.playTrack(modelData, [modelData], true)
            onOpenDetailClicked: app.openBrowseDetail(modelData)
        }

        BusyIndicator {
            anchors.centerIn: parent
            size: BusyIndicatorSize.Large
            running: page.searching
        }

        ViewPlaceholder {
            enabled: !page.searching && page.results.length === 0
            text: page.hasSearched ? "No results found" : "Search YouTube Music"
            hintText: page.hasSearched ? "Try a different query or filter" : "Type above and press search"
        }

        VerticalScrollDecorator {}
    }

    // Live Suggestions ListView (shown while typing)
    SilicaListView {
        id: suggestionsView
        anchors.top: topBar.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: miniPlayer.top
        clip: true
        visible: page.showSuggestions && page.suggestions.length > 0
        model: page.suggestions

        delegate: BackgroundItem {
            width: suggestionsView.width
            height: Theme.itemSizeSmall
            onClicked: page.runSearch(modelData)

            Row {
                anchors.fill: parent
                anchors.leftMargin: Theme.horizontalPageMargin
                anchors.rightMargin: Theme.horizontalPageMargin
                spacing: Theme.paddingMedium

                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    source: "image://theme/icon-s-search"
                    color: Theme.secondaryColor
                }

                Label {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - Theme.iconSizeSmall - Theme.paddingMedium
                    text: modelData
                    color: Theme.primaryColor
                    truncationMode: TruncationMode.Fade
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
