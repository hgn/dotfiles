import QtQuick
import Quickshell
import Quickshell.Widgets
import Quickshell.Services.Mpris

// The dynamic island: one black shape that springs between sizes.
//   idle     clock
//   compact  clock + cover/radio badge + equalizer while audio plays
//   info     hover: big clock, date, weather, privacy + active media/radio below
//   volume   OSD after a volume change
// Scroll = volume, middle click = play/pause, right click = do not disturb.
Item {
    id: island

    readonly property var player: {
        const ps = Mpris.players.values
        return ps.find(p => p.isPlaying)
            || ps.find(p => p.playbackState === MprisPlaybackState.Paused)
            || null
    }
    readonly property bool isRadio: !!(player && player.identity === "radio")
    readonly property bool hasArt: !!(player && player.trackArtUrl && String(player.trackArtUrl).length > 0)
    readonly property bool hasSeek: !!(player && !isRadio && player.lengthSupported && player.length > 0)
    readonly property string mediaTitle: {
        if (!player) return ""
        const t = player.trackTitle || player.identity || ""
        if (isRadio) {
            const idx = t.indexOf(" · ")
            return idx > 0 ? t.slice(0, idx) : t
        }
        return t
    }
    readonly property string mediaSubtitle: {
        if (!player) return ""
        if (isRadio) {
            const t = player.trackTitle || ""
            const idx = t.indexOf(" · ")
            return idx > 0 ? ("♪ " + t.slice(idx + 3)) : "Live-Stream"
        }
        return [player.trackArtist, player.trackAlbum].filter(s => s).join("  ·  ")
    }
    readonly property bool hovered: hover.hovered
    property bool osd: false
    readonly property bool privacyActive: Store.micActive || Store.camActive
    readonly property int privacyExtraW: (Store.micActive && Store.camActive) ? 76
                                       : privacyActive ? 44 : 0

    readonly property string mode: hovered ? "info"
        : osd ? "volume"
        : player ? "compact" : "idle"

    readonly property int infoBaseH: 174 + (privacyActive ? 34 : 0)
    readonly property int mediaSectionH: !player ? 0 : (hasArt || hasSeek) ? 140 : 122

    readonly property var sizes: ({
        idle:    [190 + privacyExtraW, 48],
        compact: [380 + privacyExtraW, 48],
        info:    [580, infoBaseH + mediaSectionH],
        volume:  [460, 64]
    })
    readonly property int targetW: sizes[mode][0]
    readonly property int targetH: sizes[mode][1]

    implicitWidth: shape.width
    implicitHeight: shape.height

    Connections {
        target: Store
        function onOsdSerialChanged() { island.osd = true; osdTimer.restart() }
    }
    Timer { id: osdTimer; interval: 1600; onTriggered: island.osd = false }

    // seconds only while the info view shows them; otherwise one tick a minute
    SystemClock { id: clock; precision: island.mode === "info" ? SystemClock.Seconds : SystemClock.Minutes }
    readonly property var de: Qt.locale("de_DE")
    function isoWeek(d) {
        const t = new Date(Date.UTC(d.getFullYear(), d.getMonth(), d.getDate()))
        t.setUTCDate(t.getUTCDate() + 4 - (t.getUTCDay() || 7))
        return Math.ceil(((t - Date.UTC(t.getUTCFullYear(), 0, 1)) / 86400000 + 1) / 7)
    }

    // ---- the shape ----------------------------------------------------------
    Item {
        id: shape
        x: (island.width - width) / 2
        width: island.targetW + 2 * Theme.barFlare
        height: island.targetH
        Behavior on width { SpringAnimation { spring: 3.2; damping: 0.28; epsilon: 0.4 } }
        Behavior on height { SpringAnimation { spring: 3.2; damping: 0.30; epsilon: 0.4 } }

        DockedSurface {
            property real cornerRadius: island.mode === "idle" || island.mode === "compact" ? Theme.radius : 26
            Behavior on cornerRadius { NumberAnimation { duration: 220 } }

            anchors.fill: parent
            flare: Theme.barFlare
            radius: cornerRadius
            fillColor: island.mode === "idle" || island.mode === "compact" ? Theme.glass : Theme.island
            borderColor: Store.launcherOpen ? Theme.purple
                       : Store.camActive ? Qt.rgba(Theme.green.r, Theme.green.g, Theme.green.b, 0.72)
                       : Store.micActive ? Qt.rgba(Theme.red.r, Theme.red.g, Theme.red.b, 0.72)
                       : Store.dnd ? Qt.rgba(0.88, 0.69, 0.41, 0.55)
                       : Theme.border
            Behavior on fillColor   { ColorAnimation { duration: 180 } }
            Behavior on borderColor { ColorAnimation { duration: 180 } }
        }

        HoverHandler { id: hover }

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
            onClicked: m => {
                if (m.button === Qt.RightButton) Store.dnd = !Store.dnd
                else if (m.button === Qt.MiddleButton) { if (island.player) island.player.togglePlaying() }
            }
            onWheel: w => Store.setVolume(Store.volume + (w.angleDelta.y > 0 ? 0.02 : -0.02))
        }

        // every mode is a layer that fades and scales in when active
        component Layer: Item {
            property string name
            readonly property bool on: island.mode === name
            anchors.fill: parent
            anchors.leftMargin: 14 + Theme.barFlare
            anchors.rightMargin: 14 + Theme.barFlare
            anchors.bottomMargin: 12
            anchors.topMargin: 6
            opacity: on ? 1 : 0
            scale: on ? 1 : 0.92
            visible: opacity > 0.01
            Behavior on opacity { NumberAnimation { duration: on ? 260 : 120 } }
            Behavior on scale { NumberAnimation { duration: 300; easing.type: Easing.OutBack } }
        }

        // ---- idle ------------------------------------------------------------
        Layer {
            name: "idle"
            Row {
                anchors.centerIn: parent
                spacing: 10
                Icon { code: 0xF009B; size: 16; color: Theme.yellow; visible: Store.dnd }
                Txt {
                    text: Qt.formatDateTime(clock.date, "HH:mm")
                    color: "white"; size: 20; font.weight: Font.Bold; font.letterSpacing: 1
                }
                // Live privacy pills (cam = green, mic = coral-red)
                Row {
                    visible: island.privacyActive
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 6
                    Rectangle {
                        visible: Store.camActive
                        width: 26; height: 24; radius: 7
                        color: Qt.rgba(Theme.green.r, Theme.green.g, Theme.green.b, 0.22)
                        border.width: 1
                        border.color: Qt.rgba(Theme.green.r, Theme.green.g, Theme.green.b, 0.65)
                        Icon { anchors.centerIn: parent; code: 0xF0567; size: 15; color: Theme.green }
                    }
                    Rectangle {
                        visible: Store.micActive
                        width: 26; height: 24; radius: 7
                        color: Qt.rgba(Theme.red.r, Theme.red.g, Theme.red.b, 0.22)
                        border.width: 1
                        border.color: Qt.rgba(Theme.red.r, Theme.red.g, Theme.red.b, 0.65)
                        Icon { anchors.centerIn: parent; code: 0xF036C; size: 15; color: Theme.red }
                    }
                }
            }
        }

        // ---- compact: music playing ---------------------------------------------
        Layer {
            name: "compact"
            ClippingRectangle {
                id: miniArt
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                width: 30; height: 30; radius: 8
                color: island.hasArt ? Theme.hl
                     : island.isRadio ? Qt.rgba(Theme.cyan.r, Theme.cyan.g, Theme.cyan.b, 0.16)
                     : Theme.hl
                border.width: (!island.hasArt && island.isRadio) ? 1 : 0
                border.color: Qt.rgba(Theme.cyan.r, Theme.cyan.g, Theme.cyan.b, 0.45)
                Icon {
                    anchors.centerIn: parent
                    visible: !island.hasArt
                    code: island.isRadio ? 0xF043B : 0xF0388
                    size: island.isRadio ? 17 : 16
                    color: island.isRadio ? Theme.cyan : Theme.fg
                }
                Image {
                    anchors.fill: parent
                    visible: island.hasArt
                    source: island.player ? island.player.trackArtUrl : ""
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                }
            }
            Row {
                anchors.centerIn: parent
                spacing: 10
                Txt {
                    text: Qt.formatDateTime(clock.date, "HH:mm")
                    color: "white"; size: 20; font.weight: Font.Bold; font.letterSpacing: 1
                }
                Row {
                    visible: island.privacyActive
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 6
                    Rectangle {
                        visible: Store.camActive
                        width: 26; height: 24; radius: 7
                        color: Qt.rgba(Theme.green.r, Theme.green.g, Theme.green.b, 0.22)
                        border.width: 1
                        border.color: Qt.rgba(Theme.green.r, Theme.green.g, Theme.green.b, 0.65)
                        Icon { anchors.centerIn: parent; code: 0xF0567; size: 15; color: Theme.green }
                    }
                    Rectangle {
                        visible: Store.micActive
                        width: 26; height: 24; radius: 7
                        color: Qt.rgba(Theme.red.r, Theme.red.g, Theme.red.b, 0.22)
                        border.width: 1
                        border.color: Qt.rgba(Theme.red.r, Theme.red.g, Theme.red.b, 0.65)
                        Icon { anchors.centerIn: parent; code: 0xF036C; size: 15; color: Theme.red }
                    }
                }
            }
            Row {
                id: eq
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 3
                Repeater {
                    model: 4
                    Rectangle {
                        required property int index
                        width: 4; radius: 2
                        anchors.verticalCenter: parent.verticalCenter
                        color: island.player && island.player.isPlaying ? Theme.green : Theme.dim
                        height: 6
                        SequentialAnimation on height {
                            running: island.mode === "compact" && island.player && island.player.isPlaying
                            loops: Animation.Infinite
                            NumberAnimation { to: 8 + (index * 7) % 16; duration: 180 + index * 70 }
                            NumberAnimation { to: 22 - (index * 5) % 12; duration: 220 + index * 40 }
                            NumberAnimation { to: 6; duration: 200 + index * 60 }
                        }
                    }
                }
            }
        }

        // ---- info: unified hover (clock, date, weather, privacy + active media/radio)
        Layer {
            name: "info"
            Timer {
                interval: 1000; repeat: true
                running: island.mode === "info" && island.hasSeek && island.player && island.player.isPlaying
                onTriggered: island.player.positionChanged()
            }
            Column {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 12

                // Top block: big clock, date, KW, weather, privacy (click -> calendar)
                Item {
                    width: parent.width
                    height: clockCol.implicitHeight
                    MouseArea {
                        anchors.fill: parent
                        acceptedButtons: Qt.LeftButton
                        propagateComposedEvents: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: Store.run("gnome-calendar")
                        onWheel: w => { w.accepted = false }
                    }
                    Column {
                        id: clockCol
                        anchors.horizontalCenter: parent.horizontalCenter
                        spacing: 8
                        Row {
                            anchors.horizontalCenter: parent.horizontalCenter
                            spacing: 10
                            Txt {
                                text: Qt.formatDateTime(clock.date, "HH:mm")
                                color: "white"; size: 64; font.weight: Font.Bold
                            }
                            Txt {
                                text: Qt.formatDateTime(clock.date, "ss")
                                color: Theme.purple; size: 28; font.weight: Font.Bold
                                anchors.baseline: parent.children[0].baseline
                            }
                        }
                        Row {
                            anchors.horizontalCenter: parent.horizontalCenter
                            spacing: 18
                            Txt {
                                text: island.de.toString(clock.date, "dddd, d. MMMM")
                                color: Theme.fg; size: 21; font.weight: Font.Medium
                            }
                            Txt {
                                text: "KW " + island.isoWeek(clock.date)
                                color: Theme.dim; size: 21
                            }
                            Txt { text: Store.weather; color: Theme.cyan; size: 21; visible: Store.weather !== "" }
                            Icon { code: 0xF009B; size: 20; color: Theme.yellow; visible: Store.dnd }
                        }
                        Row {
                            anchors.horizontalCenter: parent.horizontalCenter
                            visible: island.privacyActive
                            spacing: 16
                            Row {
                                visible: Store.camActive
                                spacing: 6
                                Icon { code: 0xF0567; size: 18; color: Theme.green }
                                Txt {
                                    text: "Kamera" + (Store.camApps.length > 0 ? (": " + Store.camApps.join(", ")) : " aktiv")
                                    color: Theme.green; size: 16; font.weight: Font.DemiBold
                                }
                            }
                            Row {
                                visible: Store.micActive
                                spacing: 6
                                Icon { code: 0xF036C; size: 18; color: Theme.red }
                                Txt {
                                    text: "Mikrofon" + (Store.micApps.length > 0 ? (": " + Store.micApps.join(", ")) : " aktiv")
                                    color: Theme.red; size: 16; font.weight: Font.DemiBold
                                }
                            }
                        }
                    }
                }

                // Hairline divider when audio/radio is active
                Rectangle {
                    visible: !!island.player
                    width: parent.width - 12
                    anchors.horizontalCenter: parent.horizontalCenter
                    height: 1
                    color: Qt.rgba(1, 1, 1, 0.10)
                }

                // Bottom block: active radio / media player
                Item {
                    visible: !!island.player
                    width: parent.width - 12
                    anchors.horizontalCenter: parent.horizontalCenter
                    height: Math.max(art.visible ? art.height : 0, mediaCol.implicitHeight)

                    ClippingRectangle {
                        id: art
                        visible: island.hasArt
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        width: 96; height: 96; radius: 14
                        color: Theme.hl
                        Image {
                            anchors.fill: parent
                            source: island.player ? island.player.trackArtUrl : ""
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                        }
                    }

                    Column {
                        id: mediaCol
                        anchors.left: art.visible ? art.right : parent.left
                        anchors.leftMargin: art.visible ? 16 : 0
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 6

                        Item {
                            width: parent.width; height: 26
                            Row {
                                anchors.left: parent.left
                                anchors.right: liveBadge.visible ? liveBadge.left : parent.right
                                anchors.rightMargin: liveBadge.visible ? 12 : 0
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 8
                                Icon {
                                    visible: island.isRadio
                                    anchors.verticalCenter: parent.verticalCenter
                                    code: 0xF043B; size: 20; color: Theme.cyan
                                }
                                Txt {
                                    width: parent.width - (island.isRadio ? 28 : 0)
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: island.mediaTitle
                                    color: "white"; size: 19; font.weight: Font.Bold
                                }
                            }
                            Rectangle {
                                id: liveBadge
                                visible: island.isRadio
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                height: 22; radius: 7
                                width: liveRow.implicitWidth + 14
                                readonly property bool playing: !!(island.player && island.player.isPlaying)
                                color: playing ? Qt.rgba(Theme.green.r, Theme.green.g, Theme.green.b, 0.16)
                                               : Qt.rgba(Theme.yellow.r, Theme.yellow.g, Theme.yellow.b, 0.16)
                                border.width: 1
                                border.color: playing ? Qt.rgba(Theme.green.r, Theme.green.g, Theme.green.b, 0.55)
                                                      : Qt.rgba(Theme.yellow.r, Theme.yellow.g, Theme.yellow.b, 0.55)
                                Row {
                                    id: liveRow
                                    anchors.centerIn: parent
                                    spacing: 5
                                    Rectangle {
                                        width: 6; height: 6; radius: 3
                                        anchors.verticalCenter: parent.verticalCenter
                                        color: liveBadge.playing ? Theme.green : Theme.yellow
                                    }
                                    Txt {
                                        text: liveBadge.playing ? "LIVE" : "PAUSE"
                                        size: 11; font.weight: Font.Bold
                                        color: liveBadge.playing ? Theme.green : Theme.yellow
                                    }
                                }
                            }
                        }

                        Txt {
                            width: parent.width
                            visible: text !== ""
                            text: island.mediaSubtitle
                            color: (island.isRadio && text.startsWith("♪ ")) ? Theme.cyan : Theme.dim
                            size: 15
                        }

                        Item {
                            width: parent.width; height: 18
                            visible: island.hasSeek
                            Rectangle {
                                id: bar
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width; height: 6; radius: 3
                                color: Qt.rgba(1, 1, 1, 0.12)
                                Rectangle {
                                    height: parent.height; radius: 3
                                    width: island.player && island.player.length > 0
                                           ? parent.width * Math.min(1, island.player.position / island.player.length) : 0
                                    color: Theme.green
                                }
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                enabled: island.player && island.player.canSeek
                                onClicked: m => island.player.position = island.player.length * (m.x / width)
                            }
                        }

                        Item {
                            width: parent.width; height: 34
                            function fmt(s) { s = Math.max(0, Math.floor(s)); return Math.floor(s / 60) + ":" + String(s % 60).padStart(2, "0") }
                            Txt {
                                anchors.left: parent.left
                                anchors.verticalCenter: parent.verticalCenter
                                visible: island.hasSeek
                                size: 13; color: Theme.dim
                                text: island.hasSeek
                                      ? parent.fmt(island.player.position) + " / " + parent.fmt(island.player.length) : ""
                            }
                            Row {
                                anchors.centerIn: parent
                                spacing: 8
                                Chip {
                                    visible: !island.isRadio && !!(island.player && island.player.canGoPrevious)
                                    implicitHeight: 34
                                    Icon { code: 0xF04AE; size: 22 }
                                    onClicked: if (island.player) island.player.previous()
                                }
                                Chip {
                                    implicitHeight: 34
                                    hoverColor: Qt.rgba(0.62, 0.81, 0.42, 0.25)
                                    Icon {
                                        code: island.player && island.player.isPlaying ? 0xF03E4 : 0xF040A
                                        size: 24; color: Theme.green
                                    }
                                    onClicked: if (island.player) island.player.togglePlaying()
                                }
                                Chip {
                                    visible: !island.isRadio && !!(island.player && island.player.canGoNext)
                                    implicitHeight: 34
                                    Icon { code: 0xF04AD; size: 22 }
                                    onClicked: if (island.player) island.player.next()
                                }
                                Chip {
                                    visible: island.isRadio
                                    implicitHeight: 34
                                    hoverColor: Qt.rgba(0.97, 0.46, 0.56, 0.25)
                                    Icon { code: 0xF04DB; size: 20; color: Theme.red }
                                    onClicked: Store.run(Store.home + "/bin/radio stop")
                                }
                            }
                            Txt {
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                visible: !island.isRadio
                                size: 13; color: Theme.dim
                                text: island.player ? island.player.identity : ""
                            }
                        }
                    }
                }
            }
        }

        // ---- volume OSD -----------------------------------------------------------------
        Layer {
            name: "volume"
            Row {
                anchors.centerIn: parent
                spacing: 16
                Icon {
                    code: Store.volumeIcon(Store.volume, Store.muted)
                    size: 26
                    color: Store.muted ? Theme.dim : Theme.purple
                    anchors.verticalCenter: parent.verticalCenter
                }
                Slider {
                    width: 290
                    anchors.verticalCenter: parent.verticalCenter
                    value: Store.muted ? 0 : Store.volume
                    onMoved: v => { Store.setVolume(v); osdTimer.restart() }
                }
                Txt {
                    width: 52
                    text: Store.muted ? "stumm" : Math.round(Store.volume * 100) + "%"
                    color: "white"; font.weight: Font.Bold
                    horizontalAlignment: Text.AlignRight
                    anchors.verticalCenter: parent.verticalCenter
                }
            }
        }
    }
}
