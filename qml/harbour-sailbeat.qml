import QtQuick 2.6
import Sailfish.Silica 1.0
import QtMultimedia 5.6
import Amber.Mpris 1.0
import io.thp.pyotherside 1.5
import "pages"
import "cover"
import "components"

ApplicationWindow {
    id: app

    allowedOrientations: Orientation.All
    initialPage: Component { MainPage {} }
    cover: Component { CoverPage {} }

    // --- Global playback & library state ---
    property bool backendReady: false
    property var currentTrack: null
    property var queue: []
    property int queueIndex: -1
    property bool shuffleMode: false
    property int repeatMode: 0 // 0 = off, 1 = all, 2 = one
    property bool loadingTrack: false
    property string errorBanner: ""
    property var favoriteIds: ({})
    property var offlineIds: ({})
    property var downloadingIds: ({})
    property var appSettings: ({
        "quality": "high",
        "country": "US",
        "cache_limit_mb": 250,
        "auto_offline_favorites": true
    })
    property var cacheStats: ({
        "cacheMB": 0.0,
        "offlineMB": 0.0,
        "offlineCount": 0
    })
    property int libraryVersion: 0

    readonly property bool isPlaying: player.playbackState === Audio.PlayingState
    readonly property bool isPaused: player.playbackState === Audio.PausedState
    readonly property int trackDurationMs: player.duration > 0 ? player.duration : ((currentTrack && currentTrack.durationSec) ? currentTrack.durationSec * 1000 : 0)
    readonly property bool showMiniPlayer: currentTrack !== null && pageStack.currentPage && pageStack.currentPage.objectName !== "NowPlayingPage"

    function isFavorite(videoId) {
        return !!(videoId && favoriteIds[videoId])
    }

    function isOffline(videoId) {
        return !!(videoId && offlineIds[videoId])
    }

    function isDownloading(videoId) {
        return !!(videoId && downloadingIds[videoId])
    }

    function _setFavoriteMap(idList) {
        var m = {}
        if (idList) {
            for (var i = 0; i < idList.length; i++) {
                m[idList[i]] = true
            }
        }
        favoriteIds = m
    }

    function formatMs(ms) {
        var total = Math.floor((ms || 0) / 1000)
        if (total < 0) total = 0
        var h = Math.floor(total / 3600)
        var m = Math.floor((total % 3600) / 60)
        var s = total % 60
        var ss = s < 10 ? "0" + s : "" + s
        if (h > 0) {
            var mm = m < 10 ? "0" + m : "" + m
            return h + ":" + mm + ":" + ss
        }
        return m + ":" + ss
    }

    function showToast(msg) {
        errorBanner = msg
        bannerTimer.restart()
    }

    Timer {
        id: bannerTimer
        interval: 3500
        onTriggered: app.errorBanner = ""
    }

    // --- Audio Engine ---
    Audio {
        id: player
        audioRole: Audio.MusicRole
        autoLoad: true

        onPlaybackStateChanged: app.syncMpris()
        onStatusChanged: {
            if (status === Audio.EndOfMedia) {
                app.handleTrackFinished()
            } else if (status === Audio.InvalidMedia) {
                app.loadingTrack = false
                app.showToast("Could not play track")
            } else if (status === Audio.Buffered || status === Audio.Loaded) {
                app.loadingTrack = false
            }
        }
        onError: {
            if (error !== Audio.NoError) {
                app.loadingTrack = false
                app.showToast("Playback error: " + errorString)
            }
        }
    }

    // --- Lockscreen & Bluetooth AVRCP Controls (MPRIS) ---
    MprisPlayer {
        id: mpris
        serviceName: "sailbeat"
        identity: "SailBeat"
        desktopEntry: "harbour-sailbeat"
        supportedUriSchemes: ["http", "https", "file"]
        supportedMimeTypes: ["audio/mp4", "audio/aac", "audio/mpeg", "audio/ogg"]

        canControl: true
        canPlay: app.currentTrack !== null
        canPause: app.currentTrack !== null
        canGoNext: app.queue.length > 0
        canGoPrevious: app.queue.length > 0
        canSeek: true
        canRaise: true
        hasShuffle: true
        hasLoopStatus: true

        onPlayRequested: app.play()
        onPauseRequested: app.pause()
        onPlayPauseRequested: app.togglePlayPause()
        onNextRequested: app.playNext()
        onPreviousRequested: app.playPrevious()
        onStopRequested: {
            player.stop()
            app.syncMpris()
        }
        onRaiseRequested: app.activate()
        onSeekRequested: {
            var target = player.position + Math.floor(offset / 1000)
            if (target < 0) target = 0
            player.seek(target)
        }
        onSetPositionRequested: {
            player.seek(Math.floor(position / 1000))
        }
        onShuffleRequested: {
            app.shuffleMode = shuffle
            app.syncMpris()
        }
        onLoopStatusRequested: {
            if (loopStatus === Mpris.LoopNone) app.repeatMode = 0
            else if (loopStatus === Mpris.LoopPlaylist) app.repeatMode = 1
            else if (loopStatus === Mpris.LoopTrack) app.repeatMode = 2
            app.syncMpris()
        }
    }

    function syncMpris() {
        if (player.playbackState === Audio.PlayingState) {
            mpris.playbackStatus = Mpris.Playing
        } else if (player.playbackState === Audio.PausedState) {
            mpris.playbackStatus = Mpris.Paused
        } else {
            mpris.playbackStatus = Mpris.Stopped
        }
        mpris.shuffle = shuffleMode
        if (repeatMode === 0) mpris.loopStatus = Mpris.LoopNone
        else if (repeatMode === 1) mpris.loopStatus = Mpris.LoopPlaylist
        else mpris.loopStatus = Mpris.LoopTrack

        if (currentTrack) {
            mpris.metaData.title = currentTrack.title || "SailBeat"
            mpris.metaData.contributingArtist = [currentTrack.artist || "YouTube Music"]
            mpris.metaData.albumTitle = currentTrack.album || ""
            mpris.metaData.artUrl = currentTrack.thumb || ""
            mpris.metaData.duration = trackDurationMs * 1000
        }
    }

    // --- Queue & Playback Control ---
    function playTrack(track, trackList, startRadio) {
        if (!track || !track.videoId) return
        var newQueue = []
        var idx = 0
        if (trackList && trackList.length > 0) {
            for (var i = 0; i < trackList.length; i++) {
                if (trackList[i] && trackList[i].videoId) {
                    if (trackList[i].videoId === track.videoId && newQueue.length >= 0 && idx === 0 && i > 0) {
                        idx = newQueue.length
                    }
                    newQueue.push(trackList[i])
                }
            }
            // Find exact index
            for (var j = 0; j < newQueue.length; j++) {
                if (newQueue[j].videoId === track.videoId) {
                    idx = j
                    break
                }
            }
        } else {
            newQueue = [track]
            idx = 0
        }
        queue = newQueue
        queueIndex = idx
        _playQueueIndex(idx)

        if (startRadio !== false && newQueue.length <= 1) {
            _populateRadio(track.videoId)
        }
    }

    function playQueueAt(index) {
        if (index < 0 || index >= queue.length) return
        queueIndex = index
        _playQueueIndex(index)
    }

    function _playQueueIndex(index) {
        if (index < 0 || index >= queue.length) return
        var track = queue[index]
        currentTrack = track
        loadingTrack = true
        syncMpris()
        py.call("bridge.save_queue", [queue, queueIndex], function() {})
        py.call("bridge.prepare_playback", [track], function(res) {
            if (!currentTrack || currentTrack.videoId !== res.videoId) return
            if (res.durationSec && (!currentTrack.durationSec || currentTrack.durationSec === 0)) {
                currentTrack.durationSec = res.durationSec
            }
            player.stop()
            player.source = ""
            player.source = res.streamUrl
            player.play()
            loadingTrack = false
            libraryVersion += 1
            syncMpris()
        }, function(err) {
            loadingTrack = false
            showToast("Stream error: " + err)
        })
    }

    function _populateRadio(videoId) {
        py.call("bridge.get_radio", [videoId], function(tracks) {
            if (!tracks || tracks.length <= 1) return
            if (!currentTrack || currentTrack.videoId !== videoId) return
            var updated = queue.slice()
            var existing = {}
            for (var i = 0; i < updated.length; i++) {
                existing[updated[i].videoId] = true
            }
            for (var j = 0; j < tracks.length; j++) {
                if (tracks[j].videoId && !existing[tracks[j].videoId]) {
                    existing[tracks[j].videoId] = true
                    updated.push(tracks[j])
                }
            }
            queue = updated
            py.call("bridge.save_queue", [queue, queueIndex], function() {})
        })
    }

    function startRadioFor(track) {
        if (!track || !track.videoId) return
        showToast("Starting radio for " + track.title)
        playTrack(track, [track], true)
    }

    function playNextInQueue(track) {
        if (!track || !track.videoId) return
        var q = queue.slice()
        var insertAt = queueIndex >= 0 ? queueIndex + 1 : q.length
        q.splice(insertAt, 0, track)
        queue = q
        py.call("bridge.save_queue", [queue, queueIndex], function() {})
        showToast("Playing next: " + track.title)
    }

    function addToQueue(track) {
        if (!track || !track.videoId) return
        var q = queue.slice()
        q.push(track)
        queue = q
        py.call("bridge.save_queue", [queue, queueIndex], function() {})
        showToast("Added to queue: " + track.title)
    }

    function removeFromQueue(index) {
        if (index < 0 || index >= queue.length) return
        var q = queue.slice()
        q.splice(index, 1)
        if (index < queueIndex) {
            queueIndex -= 1
        } else if (index === queueIndex) {
            if (q.length === 0) {
                player.stop()
                currentTrack = null
                queueIndex = -1
            } else {
                queue = q
                var nextIdx = index < q.length ? index : q.length - 1
                queueIndex = nextIdx
                _playQueueIndex(nextIdx)
                return
            }
        }
        queue = q
        py.call("bridge.save_queue", [queue, queueIndex], function() {})
    }

    function clearQueue() {
        if (currentTrack) {
            queue = [currentTrack]
            queueIndex = 0
        } else {
            queue = []
            queueIndex = -1
        }
        py.call("bridge.save_queue", [queue, queueIndex], function() {})
    }

    function play() {
        if (player.source && player.source.toString() !== "") {
            player.play()
        } else if (currentTrack) {
            _playQueueIndex(queueIndex >= 0 ? queueIndex : 0)
        }
    }

    function pause() {
        player.pause()
    }

    function togglePlayPause() {
        if (isPlaying) pause()
        else play()
    }

    function playNext() {
        if (queue.length === 0) return
        if (shuffleMode && queue.length > 1) {
            var nextIdx = queueIndex
            for (var tries = 0; tries < 5 && nextIdx === queueIndex; tries++) {
                nextIdx = Math.floor(Math.random() * queue.length)
            }
            playQueueAt(nextIdx)
            return
        }
        if (queueIndex + 1 < queue.length) {
            playQueueAt(queueIndex + 1)
        } else if (repeatMode === 1) {
            playQueueAt(0)
        } else if (currentTrack) {
            // Auto-extend radio when reaching end of queue
            _populateRadio(currentTrack.videoId)
        }
    }

    function playPrevious() {
        if (player.position > 4000) {
            player.seek(0)
            return
        }
        if (queueIndex > 0) {
            playQueueAt(queueIndex - 1)
        } else if (repeatMode === 1 && queue.length > 0) {
            playQueueAt(queue.length - 1)
        } else {
            player.seek(0)
        }
    }

    function handleTrackFinished() {
        if (repeatMode === 2) {
            player.seek(0)
            player.play()
            return
        }
        if (queueIndex + 1 < queue.length || shuffleMode || repeatMode === 1) {
            playNext()
        } else {
            syncMpris()
        }
    }

    function cycleRepeat() {
        repeatMode = (repeatMode + 1) % 3
        syncMpris()
    }

    function toggleFavorite(track) {
        if (!track || !track.videoId) return
        py.call("bridge.toggle_favorite", [track], function(res) {
            _setFavoriteMap(res.favorites)
            if (!res.isFavorite) {
                var om = {}
                for (var k in offlineIds) {
                    if (k !== track.videoId) om[k] = true
                }
                offlineIds = om
                showToast("Removed from favorites")
            } else {
                showToast(appSettings.auto_offline_favorites ? "Saved to favorites (downloading offline)" : "Added to favorites")
            }
            libraryVersion += 1
        })
    }

    function hasValidArtist(name) {
        if (!name) return false
        var s = ("" + name).trim()
        return s !== "" && s !== "Unknown Artist" && s !== "YouTube Music"
    }

    function openBrowseDetail(item) {
        if (!item || !item.browseId) return
        pageStack.push(Qt.resolvedUrl("pages/BrowseDetailPage.qml"), {
            "browseId": item.browseId,
            "initialTitle": item.title || "",
            "initialThumb": item.thumb || "",
            "initialKind": item.kind || "album"
        })
    }

    function openArtist(artistId, artistName, thumb) {
        if (artistId) {
            openBrowseDetail({
                "browseId": artistId,
                "title": artistName || "Artist",
                "thumb": thumb || "",
                "kind": "artist"
            })
            return
        }
        if (!hasValidArtist(artistName)) return
        showToast("Opening " + artistName + "...")
        py.call("bridge.find_artist", [artistName], function(res) {
            if (res && res.browseId) {
                openBrowseDetail(res)
            } else {
                showToast("Artist page not found")
            }
        }, function(err) {
            showToast("Could not load artist")
        })
    }

    function playBrowseCollection(item, shuffle) {
        if (!item || !item.browseId) return
        showToast("Loading " + (item.title || "tracks") + "...")
        py.call("bridge.get_browse_detail", [item.browseId], function(detail) {
            var tracks = (detail && detail.tracks) ? detail.tracks.slice() : []
            if (tracks.length === 0) {
                showToast("No playable tracks found")
                return
            }
            if (shuffle) {
                for (var i = tracks.length - 1; i > 0; i--) {
                    var j = Math.floor(Math.random() * (i + 1))
                    var tmp = tracks[i]
                    tracks[i] = tracks[j]
                    tracks[j] = tmp
                }
            }
            playTrack(tracks[0], tracks, false)
        }, function(err) {
            showToast("Failed to load tracks")
        })
    }

    function queueBrowseCollection(item) {
        if (!item || !item.browseId) return
        py.call("bridge.get_browse_detail", [item.browseId], function(detail) {
            var tracks = (detail && detail.tracks) ? detail.tracks : []
            if (tracks.length === 0) {
                showToast("No playable tracks found")
                return
            }
            var q = queue.slice()
            for (var i = 0; i < tracks.length; i++) {
                if (tracks[i] && tracks[i].videoId) q.push(tracks[i])
            }
            queue = q
            py.call("bridge.save_queue", [queue, queueIndex], function() {})
            showToast("Added " + tracks.length + " tracks to queue")
        }, function(err) {
            showToast("Failed to load tracks")
        })
    }

    function openItemActions(item) {
        if (!item) return
        pageStack.push(Qt.resolvedUrl("pages/ItemActionsPage.qml"), {
            "itemData": item
        })
    }

    function openNowPlaying() {
        if (!currentTrack) return
        if (pageStack.currentPage && pageStack.currentPage.objectName === "NowPlayingPage") return
        var prev = pageStack.previousPage(pageStack.currentPage)
        if (prev && prev.objectName === "NowPlayingPage") {
            pageStack.navigateBack()
            return
        }
        pageStack.push(Qt.resolvedUrl("pages/NowPlayingPage.qml"))
    }

    // --- PyOtherSide Python Bridge ---
    Python {
        id: py

        Component.onCompleted: {
            addImportPath("/usr/share/harbour-sailbeat/python")
            setHandler("offlineStatus", function(videoId, state) {
                var dm = {}
                for (var k in app.downloadingIds) dm[k] = app.downloadingIds[k]
                var om = {}
                for (var j in app.offlineIds) om[j] = app.offlineIds[j]
                if (state === "downloading") {
                    dm[videoId] = true
                } else if (state === "done") {
                    delete dm[videoId]
                    om[videoId] = true
                    app.libraryVersion += 1
                } else {
                    delete dm[videoId]
                }
                app.downloadingIds = dm
                app.offlineIds = om
            })
            importModule("bridge", function() {
                call("bridge.init_backend", [], function(res) {
                    app.appSettings = res.settings
                    app.cacheStats = res.cacheStats
                    app._setFavoriteMap(res.favorites)
                    if (res.queueState && res.queueState.queue && res.queueState.queue.length > 0) {
                        app.queue = res.queueState.queue
                        app.queueIndex = res.queueState.index >= 0 ? res.queueState.index : 0
                        app.currentTrack = app.queue[app.queueIndex]
                        app.syncMpris()
                    }
                    // Populate offline map from library
                    call("bridge.get_library", [], function(lib) {
                        var om = {}
                        for (var i = 0; i < lib.favorites.length; i++) {
                            if (lib.favorites[i].isOffline) om[lib.favorites[i].videoId] = true
                        }
                        app.offlineIds = om
                        app.cacheStats = lib.cacheStats
                        app.backendReady = true
                        app.libraryVersion += 1
                    })
                })
            })
        }

        onError: {
            console.log("SailBeat Python error:", traceback)
        }
    }
}
