import QtQuick 2.6
import Sailfish.Silica 1.0

BackgroundItem {
    id: card
    property var cardData: ({})

    width: Theme.itemSizeHuge * 1.35
    height: width + Theme.fontSizeSmall * 3.1

    onClicked: {
        if (cardData.kind === "song" && cardData.videoId) {
            app.playTrack(cardData, [cardData], true)
        } else if (cardData.browseId) {
            app.openBrowseDetail(cardData)
        }
    }

    onPressAndHold: app.openItemActions(cardData)

    Column {
        anchors.fill: parent
        anchors.margins: Theme.paddingSmall
        spacing: Theme.paddingSmall

        Item {
            width: parent.width
            height: width

            Rectangle {
                anchors.fill: parent
                radius: cardData.kind === "artist" ? width / 2 : 8
                color: Theme.rgba(Theme.highlightBackgroundColor, 0.22)
            }

            Image {
                anchors.fill: parent
                source: cardData.thumb || ""
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
            }
        }

        Label {
            width: parent.width
            text: cardData.title || ""
            font.pixelSize: Theme.fontSizeSmall
            color: card.highlighted ? Theme.highlightColor : Theme.primaryColor
            maximumLineCount: 1
            truncationMode: TruncationMode.Fade
        }

        Label {
            width: parent.width
            text: cardData.subtitle || cardData.artist || ""
            font.pixelSize: Theme.fontSizeExtraSmall
            color: card.highlighted ? Theme.secondaryHighlightColor : Theme.secondaryColor
            maximumLineCount: 1
            truncationMode: TruncationMode.Fade
        }
    }
}
