import QtQuick 2.6
import Sailfish.Silica 1.0
import "../components"

Page {
    id: page
    objectName: "NowPlayingPage"
    allowedOrientations: Orientation.All

    property bool showLyrics: false
    property bool loadingLyrics: false
    property string lyricsText: ""
    property string lyricsSource: ""
    property string lyricsVideoId: ""
    property var syncedLines: []
    property int activeLyricIndex: -1
    property bool lyricsManualScroll: false
    property bool seekGrace: false

    Timer {
        id: seekGraceTimer
        interval: 400
        onTriggered: {
            page.seekGrace = false
            if (!seekSlider.down) {
                seekSlider.value = player.position
            }
        }
    }

    Timer {
        id: lyricsScrollResumeTimer
        interval: 3500
        onTriggered: page.lyricsManualScroll = false
    }

    function updateActiveLyric(posMs) {
        var lines = page.syncedLines
        if (!lines || lines.length === 0) {
            if (page.activeLyricIndex !== -1) page.activeLyricIndex = -1
            return
        }
        // Slight 180ms vocal anticipation so highlighting feels snappy
        var t = (posMs || 0) + 180
        var idx = -1
        for (var i = 0; i < lines.length; i++) {
            if (lines[i].timeMs <= t) {
                idx = i
            } else {
                break
            }
        }
        if (idx !== page.activeLyricIndex) {
            page.activeLyricIndex = idx
        }
    }

    onStatusChanged: {
        // Attach Up Next Queue to the right — swipe left from Now Playing just like Jolla Media!
        if (status === PageStatus.Active && pageStack.nextPage(page) === null) {
            pageStack.pushAttached(Qt.resolvedUrl("QueuePage.qml"))
        }
    }

    Component.onCompleted: {
        seekSlider.value = player.position
    }

    function loadLyricsIfNeeded() {
        if (!app.currentTrack || !app.currentTrack.videoId) return
        if (lyricsVideoId === app.currentTrack.videoId && (lyricsText !== "" || syncedLines.length > 0 || !loadingLyrics)) return
        lyricsVideoId = app.currentTrack.videoId
        lyricsText = ""
        lyricsSource = ""
        syncedLines = []
        activeLyricIndex = -1
        lyricsManualScroll = false
        loadingLyrics = true
        var durSec = Math.floor(app.trackDurationMs / 1000)
        py.call("bridge.get_lyrics", [app.currentTrack.videoId, app.currentTrack.title || "", app.currentTrack.artist || "", durSec], function(res) {
            if (!app.currentTrack || app.currentTrack.videoId !== lyricsVideoId) return
            if (res && res.synced && res.lines && res.lines.length > 0) {
                syncedLines = res.lines
                lyricsText = res.lyrics || ""
                lyricsSource = res.source || ""
                loadingLyrics = false
                syncedLyricsView.positionViewAtBeginning()
                updateActiveLyric(player.position)
            } else {
                syncedLines = []
                activeLyricIndex = -1
                lyricsText = (res && res.available) ? res.lyrics : "Lyrics unavailable for this track."
                lyricsSource = (res && res.source) ? res.source : ""
                loadingLyrics = false
                plainLyricsFlickable.contentY = 0
            }
        }, function(err) {
            loadingLyrics = false
            syncedLines = []
            lyricsText = "Could not fetch lyrics."
            plainLyricsFlickable.contentY = 0
        })
    }

    function toggleLyrics() {
        page.showLyrics = !page.showLyrics
        if (page.showLyrics) {
            page.lyricsManualScroll = false
            page.loadLyricsIfNeeded()
            page.updateActiveLyric(player.position)
        }
    }

    Connections {
        target: app
        onCurrentTrackChanged: {
            page.lyricsVideoId = ""
            page.lyricsText = ""
            page.lyricsSource = ""
            page.syncedLines = []
            page.activeLyricIndex = -1
            page.lyricsManualScroll = false
            page.seekGrace = false
            seekGraceTimer.stop()
            seekSlider.value = 0
            syncedLyricsView.positionViewAtBeginning()
            plainLyricsFlickable.contentY = 0
            if (page.showLyrics) {
                page.loadLyricsIfNeeded()
            }
        }
    }

    Connections {
        target: player
        onPositionChanged: {
            if (!seekSlider.down && !page.seekGrace) {
                seekSlider.value = player.position
            }
            if (page.showLyrics && page.syncedLines.length > 0) {
                page.updateActiveLyric(player.position)
            }
        }
    }

    // Subtle faded artwork ambience backdrop
    // Note: opacity MUST be on OpacityRampEffect itself (ShaderEffectSource captures sourceItem at opacity 1.0)
    Image {
        id: npBackdrop
        anchors.fill: parent
        source: app.currentTrack ? (app.currentTrack.thumb || "") : ""
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
    }

    OpacityRampEffect {
        sourceItem: npBackdrop
        direction: OpacityRamp.TopToBottom
        slope: 1.4
        offset: 0.25
        opacity: 0.12
    }

    SilicaFlickable {
        anchors.fill: parent
        contentHeight: Math.max(parent.height, contentItemCol.height + Theme.paddingLarge)

        PullDownMenu {
            visible: app.currentTrack !== null

            MenuItem {
                visible: app.currentTrack !== null
                text: "Start radio"
                onClicked: app.startRadioFor(app.currentTrack)
            }
            MenuItem {
                visible: !!(app.currentTrack && (app.currentTrack.artistId || app.hasValidArtist(app.currentTrack.artist)))
                text: "Go to artist"
                onClicked: app.openArtist(app.currentTrack.artistId || "", app.currentTrack.artist || "", "")
            }
            MenuItem {
                visible: !!(app.currentTrack && app.currentTrack.albumId)
                text: "Go to album"
                onClicked: app.openBrowseDetail({
                    "browseId": app.currentTrack.albumId,
                    "title": app.currentTrack.album || "Album",
                    "thumb": app.currentTrack.thumb || "",
                    "kind": "album"
                })
            }
            MenuItem {
                text: page.showLyrics ? "Show artwork" : "Show lyrics"
                onClicked: page.toggleLyrics()
            }
        }

        Column {
            id: contentItemCol
            width: parent.width
            spacing: Theme.paddingMedium

            PageHeader {
                title: "Now Playing"
                description: (app.currentTrack && app.isOffline(app.currentTrack.videoId)) ? "Playing offline" : "YouTube Music"
            }

            // Responsive Layout: Side-by-side in landscape, stacked in portrait
            Grid {
                width: parent.width - 2 * Theme.horizontalPageMargin
                anchors.horizontalCenter: parent.horizontalCenter
                columns: page.isLandscape ? 2 : 1
                spacing: Theme.paddingLarge

                // Left / Top: Album Art OR Lyrics Panel (tap artwork to toggle lyrics)
                Item {
                    width: page.isLandscape ? (parent.width * 0.45) : parent.width
                    height: page.isLandscape ? Math.min(page.height - Theme.itemSizeLarge * 1.8, width) : Math.min(width * 0.84, page.height * 0.44)

                    BackgroundItem {
                        anchors.centerIn: parent
                        width: Math.min(parent.width, parent.height)
                        height: width
                        visible: !page.showLyrics
                        onClicked: page.toggleLyrics()

                        Rectangle {
                            anchors.fill: parent
                            color: Theme.rgba(Theme.highlightBackgroundColor, Theme.highlightBackgroundOpacity)
                            visible: artImg.status !== Image.Ready
                        }

                        Image {
                            id: artImg
                            anchors.fill: parent
                            source: app.currentTrack ? (app.currentTrack.thumb || "") : ""
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                        }
                    }

                    // Full-height Lyrics Container (fixes centered BusyIndicator + Live Synced Lyrics)
                    Item {
                        anchors.fill: parent
                        visible: page.showLyrics

                        Rectangle {
                            anchors.fill: parent
                            color: Theme.rgba(Theme.highlightDimmerColor, 0.36)
                        }

                        BusyIndicator {
                            anchors.centerIn: parent
                            size: BusyIndicatorSize.Large
                            running: page.loadingLyrics
                            visible: page.loadingLyrics
                        }

                        // Live Time-Synced Lyrics ListView (tap any line to seek!)
                        SilicaListView {
                            id: syncedLyricsView
                            anchors.fill: parent
                            clip: true
                            visible: !page.loadingLyrics && page.syncedLines.length > 0
                            model: page.syncedLines
                            currentIndex: page.activeLyricIndex
                            highlightFollowsCurrentItem: true
                            highlightMoveDuration: 320
                            preferredHighlightBegin: height * 0.34
                            preferredHighlightEnd: height * 0.56
                            highlightRangeMode: (page.lyricsManualScroll || page.activeLyricIndex < 0)
                                ? ListView.NoHighlightRange
                                : ListView.ApplyRange

                            onMovementStarted: {
                                page.lyricsManualScroll = true
                                lyricsScrollResumeTimer.stop()
                            }
                            onMovementEnded: {
                                lyricsScrollResumeTimer.restart()
                            }

                            header: Item {
                                width: syncedLyricsView.width
                                height: Math.max(Theme.paddingLarge, syncedLyricsView.height * 0.28)
                            }

                            footer: Item {
                                width: syncedLyricsView.width
                                height: Math.max(Theme.itemSizeLarge, syncedLyricsView.height * 0.30)

                                Label {
                                    anchors.top: parent.top
                                    anchors.topMargin: Theme.paddingLarge
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.leftMargin: Theme.paddingLarge
                                    anchors.rightMargin: Theme.paddingLarge
                                    text: page.lyricsSource
                                    color: Theme.secondaryColor
                                    font.pixelSize: Theme.fontSizeExtraSmall
                                    visible: text !== ""
                                }
                            }

                            delegate: BackgroundItem {
                                id: lyricRow
                                property bool isBreak: !!(modelData && modelData.isBreak)
                                property bool isActive: index === page.activeLyricIndex
                                property bool isPast: page.activeLyricIndex >= 0 && index < page.activeLyricIndex
                                property real breakProgress: {
                                    if (!isBreak) return 0.0
                                    if (isPast) return 1.0
                                    if (!isActive) return 0.0
                                    var span = Math.max(1000, (modelData.endMs || 0) - (modelData.timeMs || 0))
                                    var p = (player.position - (modelData.timeMs || 0)) / span
                                    return Math.max(0.0, Math.min(1.0, p))
                                }
                                width: syncedLyricsView.width
                                height: isBreak
                                    ? Theme.itemSizeSmall
                                    : Math.max(Theme.itemSizeExtraSmall, lyricLineLbl.implicitHeight + Theme.paddingMedium)
                                enabled: !isBreak
                                onClicked: {
                                    if (isBreak) return
                                    page.lyricsManualScroll = false
                                    lyricsScrollResumeTimer.stop()
                                    page.seekGrace = true
                                    seekGraceTimer.restart()
                                    seekSlider.value = modelData.timeMs
                                    page.activeLyricIndex = index
                                    player.seek(modelData.timeMs)
                                }

                                // Instrumental / silence countdown dots (Apple Music / YT Music style)
                                Row {
                                    visible: lyricRow.isBreak
                                    anchors.left: parent.left
                                    anchors.leftMargin: Theme.paddingLarge
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: Theme.paddingMedium

                                    Repeater {
                                        model: 3
                                        delegate: Rectangle {
                                            property real dotPhase: Math.max(0.0, Math.min(1.0, (lyricRow.breakProgress - index * 0.33) / 0.34))
                                            property real dotSize: Math.round(Theme.dp(10))
                                            width: dotSize
                                            height: dotSize
                                            radius: dotSize / 2
                                            color: lyricRow.isActive ? Theme.highlightColor : Theme.primaryColor
                                            opacity: lyricRow.isActive ? (0.24 + 0.76 * dotPhase) : (lyricRow.isPast ? 0.18 : 0.25)
                                            scale: lyricRow.isActive ? (0.9 + 0.28 * dotPhase) : 0.9

                                            Behavior on opacity { FadeAnimation { duration: 180 } }
                                        }
                                    }
                                }

                                Label {
                                    id: lyricLineLbl
                                    visible: !lyricRow.isBreak
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.leftMargin: Theme.paddingLarge
                                    anchors.rightMargin: Theme.paddingLarge
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: modelData.text || ""
                                    wrapMode: Text.Wrap
                                    font.pixelSize: lyricRow.isActive ? Theme.fontSizeLarge : Theme.fontSizeMedium
                                    font.bold: lyricRow.isActive
                                    color: (lyricRow.isActive || lyricRow.highlighted) ? Theme.highlightColor : Theme.primaryColor
                                    opacity: lyricRow.isActive ? 1.0 : (lyricRow.isPast ? 0.36 : 0.58)

                                    Behavior on opacity { FadeAnimation { duration: 200 } }
                                }
                            }

                            VerticalScrollDecorator {}
                        }

                        // Plain Static Lyrics Fallback
                        SilicaFlickable {
                            id: plainLyricsFlickable
                            anchors.fill: parent
                            visible: !page.loadingLyrics && page.syncedLines.length === 0
                            clip: true
                            contentHeight: lyricsCol.height + 2 * Theme.paddingLarge

                            Column {
                                id: lyricsCol
                                width: parent.width - 2 * Theme.paddingLarge
                                x: Theme.paddingLarge
                                y: Theme.paddingLarge
                                spacing: Theme.paddingMedium

                                Label {
                                    width: parent.width
                                    text: page.lyricsText
                                    color: Theme.primaryColor
                                    font.pixelSize: Theme.fontSizeMedium
                                    wrapMode: Text.Wrap
                                }

                                Label {
                                    width: parent.width
                                    text: page.lyricsSource
                                    color: Theme.secondaryColor
                                    font.pixelSize: Theme.fontSizeExtraSmall
                                    visible: text !== ""
                                }
                            }

                            VerticalScrollDecorator {}
                        }
                    }
                }

                // Right / Bottom: Track Info, Scrubber, Transport & Actions
                Column {
                    width: page.isLandscape ? (parent.width * 0.55 - Theme.paddingLarge) : parent.width
                    spacing: Theme.paddingSmall

                    Column {
                        width: parent.width
                        spacing: 0

                        Item {
                            width: parent.width
                            height: npTitleRow.height

                            TextMetrics {
                                id: npTitleMetrics
                                font: npTitleLbl.font
                                text: npTitleLbl.text
                            }

                            Row {
                                id: npTitleRow
                                x: page.isLandscape ? 0 : Math.round((parent.width - width) / 2)
                                spacing: Theme.paddingSmall

                                Label {
                                    id: npTitleLbl
                                    width: Math.min(Math.ceil(npTitleMetrics.advanceWidth) + 2, parent.parent.width - (npExplicit.visible ? npExplicit.width + Theme.paddingSmall : 0))
                                    text: app.currentTrack ? app.currentTrack.title : "Nothing playing"
                                    font.pixelSize: Theme.fontSizeExtraLarge
                                    color: Theme.highlightColor
                                    wrapMode: Text.Wrap
                                    maximumLineCount: 2
                                    elide: Text.ElideRight
                                    horizontalAlignment: page.isLandscape ? Text.AlignLeft : Text.AlignHCenter
                                }

                                ExplicitBadge {
                                    id: npExplicit
                                    visible: !!(app.currentTrack && app.currentTrack.isExplicit)
                                    anchors.verticalCenter: npTitleLbl.verticalCenter
                                    highlighted: true
                                    badgeSize: Math.round(Theme.fontSizeSmall * 1.1)
                                }
                            }
                        }

                        // Jolla guideline: interactive item uses primaryColor -> highlightColor on press, height >= itemSizeSmall
                        BackgroundItem {
                            id: artistLink
                            width: parent.width
                            height: Theme.itemSizeSmall
                            enabled: !!(app.currentTrack && (app.currentTrack.artistId || app.hasValidArtist(app.currentTrack.artist)))
                            visible: app.currentTrack && (app.currentTrack.artist || "") !== ""
                            onClicked: app.openArtist(app.currentTrack.artistId || "", app.currentTrack.artist || "", "")

                            Row {
                                id: artistRow
                                anchors.verticalCenter: parent.verticalCenter
                                x: page.isLandscape ? 0 : Math.round((parent.width - width) / 2)
                                spacing: Theme.paddingSmall

                                Label {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: Math.min(implicitWidth, artistLink.width - (artistLink.enabled ? Theme.iconSizeSmall + Theme.paddingSmall : 0))
                                    text: app.currentTrack ? app.currentTrack.artist : ""
                                    font.pixelSize: Theme.fontSizeMedium
                                    color: artistLink.highlighted ? Theme.highlightColor : Theme.primaryColor
                                    maximumLineCount: 1
                                    elide: Text.ElideRight
                                }

                                Icon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: artistLink.enabled
                                    width: Theme.iconSizeExtraSmall
                                    height: Theme.iconSizeExtraSmall
                                    source: "image://theme/icon-s-right"
                                    color: artistLink.highlighted ? Theme.highlightColor : Theme.secondaryColor
                                }
                            }
                        }

                        BackgroundItem {
                            id: albumLink
                            width: parent.width
                            height: Theme.itemSizeSmall * 0.85
                            enabled: !!(app.currentTrack && app.currentTrack.albumId)
                            visible: !!(app.currentTrack && app.currentTrack.album)
                            onClicked: app.openBrowseDetail({
                                "browseId": app.currentTrack.albumId,
                                "title": app.currentTrack.album || "Album",
                                "thumb": app.currentTrack.thumb || "",
                                "kind": "album"
                            })

                            Row {
                                id: albumRow
                                anchors.verticalCenter: parent.verticalCenter
                                x: page.isLandscape ? 0 : Math.round((parent.width - width) / 2)
                                spacing: Theme.paddingSmall

                                Label {
                                    id: albumLbl
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: Math.min(implicitWidth, albumLink.width - (albumExplicit.visible ? albumExplicit.width + Theme.paddingSmall : 0))
                                    text: (app.currentTrack && app.currentTrack.album) ? app.currentTrack.album : ""
                                    font.pixelSize: Theme.fontSizeSmall
                                    color: albumLink.highlighted ? Theme.highlightColor : Theme.secondaryColor
                                    maximumLineCount: 1
                                    elide: Text.ElideRight
                                }

                                ExplicitBadge {
                                    id: albumExplicit
                                    visible: !!(app.currentTrack && (app.currentTrack.albumExplicit || app.currentTrack.isExplicit))
                                    anchors.verticalCenter: parent.verticalCenter
                                    highlighted: albumLink.highlighted
                                    badgeSize: Math.round(Theme.fontSizeExtraSmall * 0.92)
                                }
                            }
                        }
                    }

                    // Progress Slider
                    Column {
                        width: parent.width
                        spacing: 0

                        Slider {
                            id: seekSlider
                            width: parent.width
                            leftMargin: Theme.paddingMedium
                            rightMargin: Theme.paddingMedium
                            minimumValue: 0
                            maximumValue: Math.max(1000, app.trackDurationMs)
                            value: 0
                            onReleased: {
                                var target = Math.floor(sliderValue)
                                page.seekGrace = true
                                seekGraceTimer.restart()
                                value = target
                                player.seek(target)
                            }
                        }

                        Item {
                            width: parent.width
                            height: Theme.fontSizeExtraSmall + Theme.paddingSmall

                            Label {
                                anchors.left: parent.left
                                text: app.formatMs((seekSlider.down || page.seekGrace) ? seekSlider.sliderValue : player.position)
                                font.pixelSize: Theme.fontSizeExtraSmall
                                color: Theme.secondaryColor
                            }

                            Label {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: app.loadingTrack ? "Buffering..." : ""
                                font.pixelSize: Theme.fontSizeExtraSmall
                                color: Theme.highlightColor
                                visible: app.loadingTrack
                            }

                            Label {
                                anchors.right: parent.right
                                text: app.formatMs(app.trackDurationMs)
                                font.pixelSize: Theme.fontSizeExtraSmall
                                color: Theme.secondaryColor
                            }
                        }
                    }

                    // Evenly aligned 5-column transport & secondary icon rows
                    Column {
                        width: Math.min(parent.width, Theme.itemSizeHuge * 4.2)
                        anchors.horizontalCenter: parent.horizontalCenter
                        spacing: Theme.paddingSmall

                        Row {
                            id: transportRow
                            width: parent.width
                            height: Theme.itemSizeLarge

                            Item {
                                width: transportRow.width / 5
                                height: parent.height
                                IconButton {
                                    anchors.centerIn: parent
                                    icon.source: "image://theme/icon-m-shuffle"
                                    highlighted: app.shuffleMode
                                    icon.color: app.shuffleMode ? Theme.highlightColor : Theme.primaryColor
                                    onClicked: {
                                        app.shuffleMode = !app.shuffleMode
                                        app.syncMpris()
                                    }
                                }
                            }

                            Item {
                                width: transportRow.width / 5
                                height: parent.height
                                IconButton {
                                    anchors.centerIn: parent
                                    icon.source: "image://theme/icon-m-previous"
                                    onClicked: app.playPrevious()
                                }
                            }

                            Item {
                                width: transportRow.width / 5
                                height: parent.height
                                IconButton {
                                    anchors.centerIn: parent
                                    icon.source: app.isPlaying ? "image://theme/icon-l-pause" : "image://theme/icon-l-play"
                                    onClicked: app.togglePlayPause()
                                }
                            }

                            Item {
                                width: transportRow.width / 5
                                height: parent.height
                                IconButton {
                                    anchors.centerIn: parent
                                    icon.source: "image://theme/icon-m-next"
                                    onClicked: app.playNext()
                                }
                            }

                            Item {
                                width: transportRow.width / 5
                                height: parent.height
                                IconButton {
                                    anchors.centerIn: parent
                                    icon.source: app.repeatMode === 2 ? "image://theme/icon-m-repeat-single" : "image://theme/icon-m-repeat"
                                    highlighted: app.repeatMode > 0
                                    icon.color: app.repeatMode > 0 ? Theme.highlightColor : Theme.primaryColor
                                    onClicked: app.cycleRepeat()
                                }
                            }
                        }

                        // Secondary Row aligned directly beneath Previous / Play / Next
                        Row {
                            id: actionsRow
                            width: parent.width
                            height: Theme.itemSizeMedium

                            Item { width: actionsRow.width / 5; height: 1 }

                            Item {
                                width: actionsRow.width / 5
                                height: parent.height
                                IconButton {
                                    anchors.centerIn: parent
                                    icon.source: (app.currentTrack && app.isFavorite(app.currentTrack.videoId))
                                        ? "image://theme/icon-m-favorite-selected"
                                        : "image://theme/icon-m-favorite"
                                    icon.color: (app.currentTrack && app.isFavorite(app.currentTrack.videoId))
                                        ? Theme.highlightColor
                                        : Theme.primaryColor
                                    onClicked: app.toggleFavorite(app.currentTrack)
                                }
                            }

                            Item {
                                width: actionsRow.width / 5
                                height: parent.height
                                IconButton {
                                    anchors.centerIn: parent
                                    icon.source: "image://theme/icon-m-note"
                                    highlighted: page.showLyrics
                                    icon.color: page.showLyrics ? Theme.highlightColor : Theme.primaryColor
                                    onClicked: page.toggleLyrics()
                                }
                            }

                            Item {
                                width: actionsRow.width / 5
                                height: parent.height
                                IconButton {
                                    anchors.centerIn: parent
                                    icon.source: "image://theme/icon-m-menu"
                                    onClicked: {
                                        if (pageStack.nextPage(page) && pageStack.nextPage(page).objectName === "QueuePage") {
                                            pageStack.navigateForward()
                                        } else {
                                            pageStack.push(Qt.resolvedUrl("QueuePage.qml"))
                                        }
                                    }
                                }
                            }

                            Item { width: actionsRow.width / 5; height: 1 }
                        }
                    }
                }
            }
        }

        VerticalScrollDecorator {}
    }

    // Sailfish-native translucent notice banner
    Item {
        z: 100
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: npToastLabel.implicitHeight + 2 * Theme.paddingMedium
        opacity: app.errorBanner !== "" ? 1.0 : 0.0
        visible: opacity > 0.0

        Behavior on opacity { FadeAnimation {} }

        PanelBackground {
            anchors.fill: parent
            position: Dock.Bottom
        }

        Label {
            id: npToastLabel
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: Theme.horizontalPageMargin
            anchors.rightMargin: Theme.horizontalPageMargin
            anchors.verticalCenter: parent.verticalCenter
            text: app.errorBanner
            color: Theme.highlightColor
            font.pixelSize: Theme.fontSizeSmall
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
        }
    }
}
