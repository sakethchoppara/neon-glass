/*
    Neon Glass video wallpaper: plays a video muted and looping, cropped to fill the screen.
    A still (the .png next to the video) shows while it loads and while it is paused; the shell pauses it
    while windows cover the desktop or power saver is on, so the video costs nothing you cannot see.
*/
import QtQuick
import QtMultimedia
import org.kde.plasma.plasmoid

WallpaperItem {
    id: root
    readonly property string videoUrl: root.configuration.VideoUrl || ""
    readonly property bool paused: !!root.configuration.Paused

    Image {
        anchors.fill: parent
        source: root.videoUrl ? root.videoUrl.replace(/\.[^.\/]+$/, ".png") : ""
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
    }
    Video {
        id: video
        anchors.fill: parent
        source: root.videoUrl
        loops: MediaPlayer.Infinite
        muted: true
        fillMode: VideoOutput.PreserveAspectCrop
        visible: playbackState !== MediaPlayer.StoppedState
    }

    // Play or pause explicitly: the player only starts by itself for the first video, so after a switch it
    // would sit stopped on the still frame.
    function sync() {
        if (!root.videoUrl) return;
        if (root.paused) video.pause(); else video.play();
    }
    onVideoUrlChanged: Qt.callLater(sync)
    onPausedChanged: sync()
    Component.onCompleted: Qt.callLater(sync)

    // watchdog: if the picture stops moving while it should play (a decoder hiccup), restart it
    property real lastPos: -1
    Timer {
        interval: 3000; repeat: true
        running: !root.paused && root.videoUrl !== ""
        onTriggered: {
            if (video.playbackState !== MediaPlayer.PlayingState || video.position === root.lastPos) {
                video.stop();
                video.play();
            }
            root.lastPos = video.position;
        }
    }
}
