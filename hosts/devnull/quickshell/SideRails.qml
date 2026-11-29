import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland

// Experimental left & right neighbour window rails for Workspace 3 (Aurora).
// Always visible on Workspace 3 (~236 px per side); hidden and zero exclusiveZone
// on all other workspaces so nothing else is affected.
// Shows all windows to the left / right of the currently focused window with:
//   - on-demand static ScreencopyView thumbnails (captureFrame(), ~0 % iGPU load)
//   - live terminal state from /dev/pts/* mtime + foreground process:
//       ● läuft   (output within 4s)
//       ⏸ steht   (non-shell process waiting for input + idle duration)
//       ✓ fertig  (back at shell prompt + idle duration)
Scope {
    id: rails

    readonly property int targetWorkspace: 3
    readonly property int railWidth: 236
    readonly property int activeWs: Hyprland.focusedMonitor && Hyprland.focusedMonitor.activeWorkspace
                                    ? Hyprland.focusedMonitor.activeWorkspace.id : 1
    readonly property bool onTargetWs: activeWs === targetWorkspace

    property var leftItems: []
    property var rightItems: []
    property string activeAddr: ""

    function normAddr(a) {
        if (!a) return ""
        return String(a).toLowerCase().replace(/^0x/, "")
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
                    rails.leftItems = j.left || []
                    rails.rightItems = j.right || []
                    rails.activeAddr = j.activeAddr || ""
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

    // Reusable window card with static on-demand ScreencopyView snapshot
    component WindowCard: Rectangle {
        id: card
        required property var item
        width: rails.railWidth - 20
        height: 184
        radius: 11

        readonly property string st: item.state || "app"
        readonly property color stColor: st === "running" ? Theme.green
                                       : st === "waiting" ? Theme.yellow
                                       : st === "idle"    ? Theme.cyan
                                       : Theme.purple
        readonly property var wlHandle: rails.waylandFor(item.address)

        color: mouse.containsMouse
            ? Qt.rgba(0.14, 0.12, 0.24, 0.90)
            : Qt.rgba(0.065, 0.060, 0.115, 0.80)
        border.width: 1
        border.color: mouse.containsMouse
            ? Qt.rgba(Theme.purple.r, Theme.purple.g, Theme.purple.b, 0.72)
            : st === "waiting"
              ? Qt.rgba(Theme.yellow.r, Theme.yellow.g, Theme.yellow.b, 0.45)
              : st === "running"
                ? Qt.rgba(Theme.green.r, Theme.green.g, Theme.green.b, 0.45)
                : Qt.rgba(Theme.purple.r, Theme.purple.g, Theme.purple.b, 0.24)

        Behavior on color { ColorAnimation { duration: 130 } }
        Behavior on border.color { ColorAnimation { duration: 150 } }

        // Capture a fresh static frame whenever:
        // 1) handle arrives, 2) terminal transitions running -> waiting/idle ("steht"),
        // 3) gentle fallback (every 4s while running, 15s while still)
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
            interval: 180
            onTriggered: if (shot.captureSource) shot.captureFrame()
        }
        Timer {
            interval: card.st === "running" ? 4000 : 15000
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
                color: Qt.rgba(0.035, 0.033, 0.065, 0.95)
                border.width: 1
                border.color: Qt.rgba(1, 1, 1, 0.07)

                ScreencopyView {
                    id: shot
                    anchors.fill: parent
                    captureSource: card.wlHandle
                    live: false
                    paintCursor: false
                }

                // Fallback placeholder while first snapshot is pending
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

                // Subtle state badge in top-right corner of thumbnail
                Rectangle {
                    anchors.top: parent.top
                    anchors.right: parent.right
                    anchors.margins: 5
                    radius: 5
                    height: 20
                    width: badgeRow.implicitWidth + 10
                    color: Qt.rgba(0.05, 0.045, 0.095, 0.86)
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
                            font.weight: Font.SemiBold
                            color: card.stColor
                            text: card.st === "running" ? "läuft"
                                : card.st === "waiting" ? ("steht " + card.item.idleText)
                                : card.st === "idle"    ? ("fertig " + card.item.idleText)
                                : "App"
                        }
                    }
                }
            }

            // Process & directory / title info
            Row {
                width: parent.width
                spacing: 6
                Txt {
                    text: card.item.isTerm ? (card.item.fgProc || "shell") : (card.item.class || "App")
                    size: 13
                    font.weight: Font.SemiBold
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
                color: Qt.rgba(0.75, 0.79, 0.96, 0.72)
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
                if (card.item.address) {
                    Hyprland.dispatch("hl.dsp.focus({ window = \"address:" + card.item.address + "\" })")
                }
            }
        }
    }

    // Left rail (windows to the left of the active window on WS 3)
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
            color: "transparent"
            WlrLayershell.namespace: "qs-siderails"
            WlrLayershell.layer: WlrLayer.Top
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

            Rectangle {
                anchors.fill: parent
                anchors.margins: 6
                anchors.leftMargin: 6
                anchors.rightMargin: 4
                radius: 14
                color: Qt.rgba(0.055, 0.050, 0.095, 0.44)
                border.width: 1
                border.color: Qt.rgba(Theme.purple.r, Theme.purple.g, Theme.purple.b, 0.18)

                Column {
                    anchors.fill: parent
                    anchors.margins: 8
                    spacing: 10

                    Row {
                        width: parent.width
                        spacing: 6
                        leftPadding: 4
                        Txt {
                            text: "◀  LINKS"
                            size: 12
                            font.weight: Font.SemiBold
                            font.letterSpacing: 1.2
                            color: rails.leftItems.length > 0 ? Theme.purple : Theme.dim
                        }
                        Txt {
                            visible: rails.leftItems.length > 0
                            text: "(" + rails.leftItems.length + ")"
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
                                model: rails.leftItems
                                delegate: WindowCard {
                                    required property var modelData
                                    item: modelData
                                }
                            }
                        }
                    }
                }

                Txt {
                    anchors.centerIn: parent
                    visible: rails.leftItems.length === 0
                    text: "keine Fenster\nlinks"
                    horizontalAlignment: Text.AlignHCenter
                    size: 12
                    color: Qt.rgba(0.45, 0.49, 0.66, 0.45)
                }
            }
        }
    }

    // Right rail (windows to the right of the active window on WS 3)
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
            color: "transparent"
            WlrLayershell.namespace: "qs-siderails"
            WlrLayershell.layer: WlrLayer.Top
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

            Rectangle {
                anchors.fill: parent
                anchors.margins: 6
                anchors.leftMargin: 4
                anchors.rightMargin: 6
                radius: 14
                color: Qt.rgba(0.055, 0.050, 0.095, 0.44)
                border.width: 1
                border.color: Qt.rgba(Theme.purple.r, Theme.purple.g, Theme.purple.b, 0.18)

                Column {
                    anchors.fill: parent
                    anchors.margins: 8
                    spacing: 10

                    Row {
                        width: parent.width
                        spacing: 6
                        leftPadding: 4
                        Txt {
                            text: "RECHTS  ▶"
                            size: 12
                            font.weight: Font.SemiBold
                            font.letterSpacing: 1.2
                            color: rails.rightItems.length > 0 ? Theme.purple : Theme.dim
                        }
                        Txt {
                            visible: rails.rightItems.length > 0
                            text: "(" + rails.rightItems.length + ")"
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
                                model: rails.rightItems
                                delegate: WindowCard {
                                    required property var modelData
                                    item: modelData
                                }
                            }
                        }
                    }
                }

                Txt {
                    anchors.centerIn: parent
                    visible: rails.rightItems.length === 0
                    text: "keine Fenster\nrechts"
                    horizontalAlignment: Text.AlignHCenter
                    size: 12
                    color: Qt.rgba(0.45, 0.49, 0.66, 0.45)
                }
            }
        }
    }
}
