import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland

// Left & right neighbour window rails for Workspace 3 (Aurora).
// Always visible on Workspace 3 (236 px opaque rails per side so off-screen
// scrolling columns never bleed through); hidden with exclusiveZone = 0 on all
// other workspaces.
//
// Flicker-free architecture:
//   - Repeater models hold stable window address lists (leftAddrs / rightAddrs)
//     that only change when windows open, close, or focus changes.
//   - 2-second polling updates `metaByAddr` in place without recreating any
//     WindowCard or ScreencopyView.
Scope {
    id: rails

    readonly property int targetWorkspace: 3
    readonly property int railWidth: 236
    readonly property int activeWs: Hyprland.focusedMonitor && Hyprland.focusedMonitor.activeWorkspace
                                    ? Hyprland.focusedMonitor.activeWorkspace.id : 1
    readonly property bool onTargetWs: activeWs === targetWorkspace

    property var leftAddrs: []
    property var rightAddrs: []
    property var metaByAddr: ({})
    property string activeAddr: ""

    function normAddr(a) {
        if (!a) return ""
        return String(a).toLowerCase().replace(/^0x/, "")
    }

    function sameList(a, b) {
        if (!a || !b || a.length !== b.length) return false
        for (let i = 0; i < a.length; i++) {
            if (a[i] !== b[i]) return false
        }
        return true
    }

    function waylandFor(addr) {
        const want = normAddr(addr)
        if (!want) return null
        const list = Hyprland.toplevels.values
        for (let i = 0; i < list.length; i++) {
            const tl = list[i]
            if (tl && normAddr(tl.address) === want) return tl.wayland
        }
        return null
    }

    function refreshNow() {
        if (!rails.onTargetWs) return
        if (!pollProc.running) pollProc.running = true
    }

    onOnTargetWsChanged: {
        if (onTargetWs) {
            Hyprland.refreshToplevels()
            refreshNow()
        }
    }

    Connections {
        target: Hyprland
        function onActiveToplevelChanged() {
            if (rails.onTargetWs) {
                Hyprland.refreshToplevels()
                quickRefresh.restart()
            }
        }
        function onRawEvent(ev) {
            if (!rails.onTargetWs) return
            const n = ev.name
            if (n === "openwindow" || n === "closewindow" || n === "movewindow"
                || n === "activewindow" || n === "windowtitlev2" || n === "workspace") {
                quickRefresh.restart()
            }
        }
    }

    Timer {
        id: quickRefresh
        interval: 120
        onTriggered: rails.refreshNow()
    }

    Process {
        id: pollProc
        command: [Store.home + "/.local/bin/wm-term-status", String(rails.targetWorkspace)]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const j = JSON.parse(text)
                    const left = j.left || []
                    const right = j.right || []

                    const nextMeta = {}
                    const nextLeft = []
                    for (let i = 0; i < left.length; i++) {
                        nextLeft.push(left[i].address)
                        nextMeta[left[i].address] = left[i]
                    }
                    const nextRight = []
                    for (let i = 0; i < right.length; i++) {
                        nextRight.push(right[i].address)
                        nextMeta[right[i].address] = right[i]
                    }

                    // Update metadata in place first so existing cards never flicker
                    rails.metaByAddr = nextMeta
                    rails.activeAddr = j.activeAddr || ""
                    if (!rails.sameList(rails.leftAddrs, nextLeft)) rails.leftAddrs = nextLeft
                    if (!rails.sameList(rails.rightAddrs, nextRight)) rails.rightAddrs = nextRight
                } catch (e) {}
            }
        }
    }

    Timer {
        interval: 2000
        running: rails.onTargetWs
        repeat: true
        triggeredOnStart: true
        onTriggered: rails.refreshNow()
    }

    // Reusable window card keyed by stable window address (zero rebuild on poll)
    component WindowCard: Rectangle {
        id: card
        required property string addr
        readonly property var item: rails.metaByAddr[addr] || ({
            address: addr, class: "", title: "", isTerm: false,
            state: "app", fgProc: "", cwdShort: "", idleSec: 0, idleText: "", label: ""
        })

        width: rails.railWidth - 20
        height: 184
        radius: 10

        readonly property string st: item.state || "app"
        readonly property color stColor: st === "running" ? Theme.green
                                       : st === "waiting" ? Theme.yellow
                                       : st === "idle"    ? Theme.cyan
                                       : Theme.purple
        readonly property var wlHandle: rails.waylandFor(addr)

        color: mouse.containsMouse
            ? Qt.rgba(0.15, 0.13, 0.25, 1.0)
            : Qt.rgba(0.085, 0.080, 0.140, 1.0)
        border.width: 1
        border.color: mouse.containsMouse
            ? Qt.rgba(Theme.purple.r, Theme.purple.g, Theme.purple.b, 0.78)
            : st === "waiting"
              ? Qt.rgba(Theme.yellow.r, Theme.yellow.g, Theme.yellow.b, 0.48)
              : st === "running"
                ? Qt.rgba(Theme.green.r, Theme.green.g, Theme.green.b, 0.48)
                : Qt.rgba(Theme.purple.r, Theme.purple.g, Theme.purple.b, 0.22)

        Behavior on color { ColorAnimation { duration: 130 } }
        Behavior on border.color { ColorAnimation { duration: 150 } }

        // Capture a static frame once on mount, when output stops (running -> waiting/idle),
        // on hover, and on a gentle low-frequency fallback timer (never destroys the view).
        property string prevState: ""
        onStChanged: {
            if (prevState === "running" && (st === "waiting" || st === "idle")) {
                snapDelay.restart()
            }
            prevState = st
        }
        onWlHandleChanged: {
            if (wlHandle) snapDelay.restart()
        }
        Component.onCompleted: {
            prevState = st
            if (wlHandle) snapDelay.restart()
        }

        Timer {
            id: snapDelay
            interval: 160
            onTriggered: if (shot.captureSource) shot.captureFrame()
        }
        Timer {
            interval: card.st === "running" ? 4000 : 20000
            running: rails.onTargetWs && card.wlHandle !== null
            repeat: true
            onTriggered: if (shot.captureSource) shot.captureFrame()
        }

        Column {
            anchors.fill: parent
            anchors.margins: 8
            spacing: 7

            // Thumbnail viewport (static ScreencopyView, clipped cleanly)
            Rectangle {
                width: parent.width
                height: 112
                radius: 7
                clip: true
                color: "#090910"
                border.width: 1
                border.color: Qt.rgba(1, 1, 1, 0.07)

                ScreencopyView {
                    id: shot
                    anchors.fill: parent
                    captureSource: card.wlHandle
                    live: false
                    paintCursor: false
                }

                // Fallback placeholder only before first frame has been captured
                Column {
                    anchors.centerIn: parent
                    spacing: 4
                    visible: !shot.hasContent
                    Icon {
                        anchors.horizontalCenter: parent.horizontalCenter
                        code: card.item.isTerm ? 0xF018D : 0xF05AF
                        size: 26
                        color: Theme.dim
                    }
                    Txt {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: card.item.fgProc || card.item.class
                        size: 12
                        color: Theme.dim
                    }
                }

                // State badge in top-right corner of thumbnail
                Rectangle {
                    anchors.top: parent.top
                    anchors.right: parent.right
                    anchors.margins: 5
                    radius: 5
                    height: 20
                    width: badgeRow.implicitWidth + 10
                    color: Qt.rgba(0.05, 0.045, 0.095, 0.90)
                    border.width: 1
                    border.color: Qt.rgba(card.stColor.r, card.stColor.g, card.stColor.b, 0.55)

                    Row {
                        id: badgeRow
                        anchors.centerIn: parent
                        spacing: 4
                        Rectangle {
                            width: 7
                            height: 7
                            radius: 3.5
                            anchors.verticalCenter: parent.verticalCenter
                            color: card.stColor
                        }
                        Txt {
                            size: 11
                            font.weight: Font.DemiBold
                            color: card.stColor
                            text: card.st === "running" ? "läuft"
                                : card.st === "waiting" ? ("steht " + card.item.idleText)
                                : card.st === "idle"    ? ("fertig " + card.item.idleText)
                                : "App"
                        }
                    }
                }
            }

            // Process & idle duration
            Row {
                width: parent.width
                spacing: 6
                Txt {
                    text: card.item.isTerm ? (card.item.fgProc || "shell") : (card.item.class || "App")
                    size: 13
                    font.weight: Font.DemiBold
                    color: Theme.fgBright
                    elide: Text.ElideRight
                    width: Math.min(implicitWidth, parent.width - (idleLbl.visible ? idleLbl.implicitWidth + 8 : 0))
                }
                Txt {
                    id: idleLbl
                    visible: card.item.isTerm && card.item.idleText !== ""
                    text: "· " + (card.st === "running" ? "aktiv" : card.item.idleText)
                    size: 12
                    color: card.stColor
                }
            }

            Txt {
                width: parent.width
                text: card.item.label || card.item.title || ""
                size: 12
                color: Qt.rgba(0.75, 0.79, 0.96, 0.74)
                elide: Text.ElideRight
            }
        }

        MouseArea {
            id: mouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onEntered: if (shot.captureSource) shot.captureFrame()
            onClicked: {
                if (card.addr) {
                    Hyprland.dispatch("hl.dsp.focus({ window = \"address:" + card.addr + "\" })")
                }
            }
        }
    }

    // Left rail (solid opaque backdrop cleanly separated from main window)
    Variants {
        model: Quickshell.screens

        PanelWindow {
            required property var modelData
            screen: modelData
            visible: rails.onTargetWs

            anchors { left: true; top: true; bottom: true }
            margins.top: Theme.barHeight
            implicitWidth: rails.railWidth
            exclusiveZone: rails.onTargetWs ? rails.railWidth : 0
            color: "#0d0d16"
            WlrLayershell.namespace: "qs-siderails"
            WlrLayershell.layer: WlrLayer.Top
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

            // Crisp right-edge separator towards center window
            Rectangle {
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.right: parent.right
                width: 1
                color: Qt.rgba(Theme.purple.r, Theme.purple.g, Theme.purple.b, 0.24)
            }

            Column {
                anchors.fill: parent
                anchors.margins: 10
                spacing: 10

                Row {
                    width: parent.width
                    spacing: 6
                    leftPadding: 2
                    Txt {
                        text: "◀  LINKS"
                        size: 12
                        font.weight: Font.DemiBold
                        font.letterSpacing: 1.2
                        color: rails.leftAddrs.length > 0 ? Theme.purple : Theme.dim
                    }
                    Txt {
                        visible: rails.leftAddrs.length > 0
                        text: "(" + rails.leftAddrs.length + ")"
                        size: 12
                        color: Theme.dim
                    }
                }

                Flickable {
                    width: parent.width
                    height: parent.height - 28
                    contentHeight: leftCol.implicitHeight
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds

                    Column {
                        id: leftCol
                        width: parent.width
                        spacing: 10
                        Repeater {
                            model: rails.leftAddrs
                            delegate: WindowCard {
                                required property string modelData
                                addr: modelData
                            }
                        }
                    }
                }
            }

            Txt {
                anchors.centerIn: parent
                visible: rails.leftAddrs.length === 0
                text: "keine Fenster\nlinks"
                horizontalAlignment: Text.AlignHCenter
                size: 12
                color: Qt.rgba(0.45, 0.49, 0.66, 0.45)
            }
        }
    }

    // Right rail (solid opaque backdrop cleanly separated from main window)
    Variants {
        model: Quickshell.screens

        PanelWindow {
            required property var modelData
            screen: modelData
            visible: rails.onTargetWs

            anchors { right: true; top: true; bottom: true }
            margins.top: Theme.barHeight
            implicitWidth: rails.railWidth
            exclusiveZone: rails.onTargetWs ? rails.railWidth : 0
            color: "#0d0d16"
            WlrLayershell.namespace: "qs-siderails"
            WlrLayershell.layer: WlrLayer.Top
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

            // Crisp left-edge separator towards center window
            Rectangle {
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.left: parent.left
                width: 1
                color: Qt.rgba(Theme.purple.r, Theme.purple.g, Theme.purple.b, 0.24)
            }

            Column {
                anchors.fill: parent
                anchors.margins: 10
                spacing: 10

                Row {
                    width: parent.width
                    spacing: 6
                    leftPadding: 2
                    Txt {
                        text: "RECHTS  ▶"
                        size: 12
                        font.weight: Font.DemiBold
                        font.letterSpacing: 1.2
                        color: rails.rightAddrs.length > 0 ? Theme.purple : Theme.dim
                    }
                    Txt {
                        visible: rails.rightAddrs.length > 0
                        text: "(" + rails.rightAddrs.length + ")"
                        size: 12
                        color: Theme.dim
                    }
                }

                Flickable {
                    width: parent.width
                    height: parent.height - 28
                    contentHeight: rightCol.implicitHeight
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds

                    Column {
                        id: rightCol
                        width: parent.width
                        spacing: 10
                        Repeater {
                            model: rails.rightAddrs
                            delegate: WindowCard {
                                required property string modelData
                                addr: modelData
                            }
                        }
                    }
                }
            }

            Txt {
                anchors.centerIn: parent
                visible: rails.rightAddrs.length === 0
                text: "keine Fenster\nrechts"
                horizontalAlignment: Text.AlignHCenter
                size: 12
                color: Qt.rgba(0.45, 0.49, 0.66, 0.45)
            }
        }
    }
}
