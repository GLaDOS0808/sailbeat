import QtQuick 2.6
import Sailfish.Silica 1.0
import "../components"

Page {
    id: page
    objectName: "SettingsPage"
    allowedOrientations: Orientation.All

    property var countries: ["US", "GB", "CA", "MX", "DE", "FR", "FI", "JP", "KR", "AU"]

    function refreshStats() {
        py.call("bridge.get_library", [], function(lib) {
            if (lib && lib.cacheStats) app.cacheStats = lib.cacheStats
        })
    }

    Component.onCompleted: refreshStats()

    RemorsePopup {
        id: cacheRemorse
    }

    SilicaFlickable {
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: miniPlayer.top
        clip: true
        contentHeight: col.height + Theme.paddingLarge

        Column {
            id: col
            width: parent.width
            spacing: Theme.paddingSmall

            PageHeader {
                title: "Settings"
            }

            SectionHeader {
                text: "Playback"
            }

            ComboBox {
                label: "Audio quality"
                currentIndex: app.appSettings.quality === "low" ? 1 : 0
                menu: ContextMenu {
                    MenuItem {
                        text: "High (128 kbps AAC)"
                        onClicked: py.call("bridge.update_setting", ["quality", "high"], function(s) { app.appSettings = s })
                    }
                    MenuItem {
                        text: "Data saver (48 kbps HE-AAC)"
                        onClicked: py.call("bridge.update_setting", ["quality", "low"], function(s) { app.appSettings = s })
                    }
                }
            }

            ComboBox {
                label: "Content region"
                currentIndex: {
                    var idx = page.countries.indexOf(app.appSettings.country || "US")
                    return idx >= 0 ? idx : 0
                }
                menu: ContextMenu {
                    Repeater {
                        model: page.countries
                        delegate: MenuItem {
                            text: modelData
                            onClicked: py.call("bridge.update_setting", ["country", modelData], function(s) { app.appSettings = s })
                        }
                    }
                }
            }

            SectionHeader {
                text: "Offline & Cache"
            }

            TextSwitch {
                text: "Auto-download favorites offline"
                description: "Saves favorited songs locally for instant offline playback"
                checked: app.appSettings.auto_offline_favorites
                onCheckedChanged: {
                    py.call("bridge.update_setting", ["auto_offline_favorites", checked ? "1" : "0"], function(s) {
                        app.appSettings = s
                    })
                }
            }

            DetailItem {
                label: "Offline favorites"
                value: app.cacheStats.offlineCount + " tracks (" + app.cacheStats.offlineMB + " MB)"
            }

            DetailItem {
                label: "Stream cache"
                value: app.cacheStats.cacheMB + " MB / " + app.appSettings.cache_limit_mb + " MB"
            }

            Button {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "Clear stream cache"
                onClicked: cacheRemorse.execute("Clearing stream cache", function() {
                    py.call("bridge.clear_cache", [], function(stats) {
                        app.cacheStats = stats
                        app.showToast("Stream cache cleared")
                    })
                })
            }

            SectionHeader {
                text: "About"
            }

            DetailItem {
                label: "Application"
                value: "SailBeat v1.1.4"
            }

            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * Theme.horizontalPageMargin
                text: "Native Sailfish OS YouTube Music client. Unofficial and not affiliated with YouTube or Google."
                font.pixelSize: Theme.fontSizeExtraSmall
                color: Theme.secondaryColor
                wrapMode: Text.Wrap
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
