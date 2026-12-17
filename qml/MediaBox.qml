import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import WhatevrKde
import "Helpers.js" as H

// a picture, video, gif, round video or sticker inside a bubble
Item {
    id: box

    required property var message   // the MessageRow
    property real maxWidth: Kirigami.Units.gridUnit * 18
    property real maxHeight: Kirigami.Units.gridUnit * 20

    readonly property string kind: message.body_case
    readonly property var media: H.mediaOf(message) || ({})
    readonly property bool isSticker: kind === "sticker"
    // a GIF file plays in the bubble itself, like a sticker
    readonly property bool gifFile: H.isGifFile(message)
    readonly property bool isVideo: H.isVideo(kind) && !gifFile
    readonly property bool hasFile: !!media.path
    // an animated sticker (WebP): its still picture under the animation
    readonly property bool playable: isSticker && !!message.sticker && !!message.sticker.animated && hasFile
    readonly property bool stillOnly: isVideo || (isSticker && !!media.mime && !media.mime.startsWith("image/"))
    readonly property string shownPath: stillOnly ? (media.thumbnail_path || "")
                                                  : (media.path || media.thumbnail_path || "")
    // the frames, once something plays them: the still picture then goes,
    // or it would show through a sticker's transparent parts
    readonly property bool animating: animated.status === Image.Ready
    // what AnimatedImage plays: the file
    readonly property string animUrl: gifFile ? (hasFile && visibleNow ? Desktop.fileUrl(media.path) : "")
                                      : playable && mayAnimate ? Desktop.fileUrl(media.path) : ""
    readonly property bool visibleNow: visible && Qt.application.state === Qt.ApplicationActive
    // stickers and emoji play only while seen, and only with Settings.animatedStickers
    readonly property bool mayAnimate: visibleNow && Settings.animatedStickers

    signal openRequested(var message)

    readonly property real naturalW: media.width > 0 ? media.width : Kirigami.Units.gridUnit * 16
    readonly property real naturalH: media.height > 0 ? media.height : Kirigami.Units.gridUnit * 12
    readonly property real scale_: isSticker ? Math.min(1, Kirigami.Units.gridUnit * 8 / Math.max(naturalW, naturalH))
                                             : Math.min(1, maxWidth / naturalW, maxHeight / naturalH)

    implicitWidth: Math.max(Kirigami.Units.gridUnit * 6, naturalW * scale_)
    implicitHeight: Math.max(Kirigami.Units.gridUnit * (isSticker ? 4 : 5), naturalH * scale_)

    Rectangle {
        anchors.fill: parent
        radius: box.kind === "video_note" ? width / 2 : Kirigami.Units.cornerRadius
        color: box.isSticker ? "transparent" : Qt.rgba(0, 0, 0, 0.15)
        clip: true

        Image {
            id: img
            anchors.fill: parent
            source: Desktop.thumbUrl(box.shownPath)
            visible: !box.animating
            fillMode: box.isSticker ? Image.PreserveAspectFit : Image.PreserveAspectCrop
            asynchronous: true
            smooth: true
            sourceSize.width: Math.ceil(box.implicitWidth * Screen.devicePixelRatio)
            sourceSize.height: Math.ceil(box.implicitHeight * Screen.devicePixelRatio)
            // the thumbnail is tiny; let it be a blur until the real one lands
            opacity: status === Image.Ready ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Kirigami.Units.shortDuration } }
        }

        AnimatedImage {
            id: animated
            anchors.fill: parent
            visible: source.toString() !== ""
            // WhatsApp's animated WebP as it is
            source: box.animUrl
            fillMode: box.gifFile ? Image.PreserveAspectCrop : Image.PreserveAspectFit
            // no frame cache: with it every sticker keeps all its frames
            // decoded at full size (a 512 px, 60-frame one is ~60 MB), and
            // they are decoded at the size they are drawn at
            cache: false
            // (stickers are square; a box would stretch frames to fill it;
            // a GIF's box has the GIF's own shape)
            sourceSize.width: Math.ceil((box.gifFile ? width : Math.min(width, height)) * Screen.devicePixelRatio)
            sourceSize.height: Math.ceil((box.gifFile ? height : Math.min(width, height)) * Screen.devicePixelRatio)
            // only animated while somebody can see it
            playing: box.visibleNow
        }
    }

    // video: play badge and length
    Rectangle {
        visible: box.isVideo
        anchors.centerIn: parent
        width: Kirigami.Units.iconSizes.large + Kirigami.Units.largeSpacing
        height: width
        radius: width / 2
        color: Qt.rgba(0, 0, 0, 0.55)
        Kirigami.Icon {
            anchors.centerIn: parent
            width: Kirigami.Units.iconSizes.medium
            height: width
            source: "media-playback-start"
            color: "white"
            isMask: true
        }
    }

    Rectangle {
        visible: box.isVideo && box.media.duration_ms > 0 || (!box.hasFile && !box.isSticker && box.media.size_bytes > 0)
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        anchors.margins: Kirigami.Units.smallSpacing
        radius: Kirigami.Units.cornerRadius
        color: Qt.rgba(0, 0, 0, 0.6)
        width: badge.implicitWidth + Kirigami.Units.smallSpacing * 2
        height: badge.implicitHeight + 2
        Text {
            id: badge
            anchors.centerIn: parent
            color: "white"
            font: Kirigami.Theme.smallFont
            text: {
                const parts = [];
                if (box.isVideo && box.media.duration_ms > 0)
                    parts.push(Desktop.formatDuration(box.media.duration_ms));
                if (!box.hasFile && box.media.size_bytes > 0)
                    parts.push(Desktop.formatSize(box.media.size_bytes));
                return parts.join(" · ");
            }
        }
    }

    // not here yet: download button or progress
    Rectangle {
        visible: !box.hasFile && !box.isVideo
        anchors.centerIn: parent
        width: Kirigami.Units.iconSizes.large + Kirigami.Units.largeSpacing
        height: width
        radius: width / 2
        color: Qt.rgba(0, 0, 0, 0.55)
        Kirigami.Icon {
            anchors.centerIn: parent
            visible: !box.media.downloading
            width: Kirigami.Units.iconSizes.medium
            height: width
            source: box.media.download_error ? "view-refresh" : "download"
            color: "white"
            isMask: true
        }
        Loader {
            anchors.fill: parent
            active: !!box.media.downloading
            sourceComponent: QQC2.BusyIndicator { running: true }
        }
    }

    HoverHandler {
        cursorShape: Qt.PointingHandCursor
    }

    TapHandler {
        acceptedButtons: Qt.LeftButton
        onTapped: {
            if (box.isVideo || box.hasFile)
                box.openRequested(box.message);
            else if (!box.media.downloading)
                Messenger.call("media_download", {message_id: box.message.id});
        }
    }

    QQC2.ToolTip.visible: !!box.media.download_error && hover.hovered
    QQC2.ToolTip.text: box.media.download_error || ""
    HoverHandler { id: hover }
}
