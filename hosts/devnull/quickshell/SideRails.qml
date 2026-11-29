import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland

// Minimalist left & right neighbour window rails for Workspace 3 (Aurora).
// Each card shows only:
//   1. Clean static window thumbnail (ScreencopyView, live: false -> ~0 % iGPU)
//   2. App / foreground process name (+ tiny idle age on the right)
//   3. Visual activity bar underneath:
//        - Full bright green while output is actively changing
//        - Smoothly shrinks over time as the screen stays still:
//            * warm gold  = non-shell process waiting / standing still
//            * cool cyan  = shell prompt idle / finished
//            * dim purple = non-terminal app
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
    property int toplevelRev: 0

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

    // Return the HyprlandToplevel object (not .wayland directly) so each card
    // binds reactively to `hyprTl.wayland` as soon as Wayland mapping arrives.
    function hyprFor(addr, _rev) {
        const want = normAddr(addr)
        if (!want) return null
        const list = Hyprland.toplevels.values
        for (let i = 0; i < list.length; i++) {
            const tl = list[i]
            if (tl && normAddr(tl.address) === want) return tl
        }
        return null
    }

    // Logarithmic decay from 1.0 (active now) down to 0.08 (idle >= 1h)
    function activityFill(item) {
        if (!item || !item.isTerm) return 0.14
        if (item.state === "running") return 1.0
        const s = Math.max(1, item.idleSec || 0)
        // log10(5s)~0.7 -> ~0.88, 60s -> ~0.58, 5m -> ~0.39, 30m -> ~0.18, 1h+ -> 0.08
        const f = 1.0 - (Math.log(s) / Math.log(3600)) * 0.90
        return Math.max(0.08, Math.min(0.92, f))
    }

    function displayName(item) {
        if (!item) return ""
        if (item.isTerm) return item.fgProc || "terminal"
        const cls = item.class || ""
        if (!cls) return item.title || ""
        const base = cls.includes(".") ? cls.split(".").pop() : cls
        return base.charAt(0).toUpperCase() + base.slice(1)
    }

    function refreshNow() {
        if (!rails.onTargetWs) return
        if (!pollProc.running) pollProc.running = true
    }

    onOnTargetWsChanged: {
        if (onTargetWs) {
            Hyprland.refreshToplevels()
            toplevelRev++
            refreshNow()
        }
    }

    Connections {
        target: Hyprland
        function onActiveToplevelChanged() {
            if (rails.onTargetWs) {
                Hyprland.refreshToplevels()
                rails.toplevelRev++
                quickRefresh.restart()
            }
        }
        function onRawEvent(ev) {
            if (!rails.onTargetWs) return
            const n = ev.name
            if (n === "openwindow" || n === "closewindow" || n === "movewindow"
                || n === "activewindow" || n === "windowtitlev2" || n === "workspace") {
                Hyprland.refreshToplevels()
                rails.toplevelRev++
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

                    rails.metaByAddr = nextMeta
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

    component WindowCard: Rectangle {
        id: card
        required property string addr
        readonly property var item: rails.metaByAddr[addr] || ({
            address: addr, class: "", title: "", isTerm: false,
            state: "app", fgProc: "", idleSec: 0, idleText: ""
        })

        width: rails.railWidth - 20
        height: 164
        radius: 10

        readonly property string st: item.state || "app"
        readonly property color barColor: st === "running" ? Theme.green
                                        : st === "waiting" ? Theme.yellow
                                        : st === "idle"    ? Theme.cyan
                                        : Theme.dim
        readonly property real fillRatio: rails.activityFill(item)
        readonly property var hyprTl: rails.hyprFor(addr, rails.toplevelRev)
        readonly property var wlHandle: hyprTl ? hyprTl.wayland : null
        property bool rearming: false

        color: mouse.containsMouse
            ? Qt.rgba(0.145, 0.125, 0.245, 1.0)
            : Qt.rgba(0.082, 0.078, 0.132, 1.0)
        border.width: 1
        border.color: mouse.containsMouse
            ? Qt.rgba(Theme.purple.r, Theme.purple.g, Theme.purple.b, 0.75)
            : st === "running"
              ? Qt.rgba(Theme.green.r, Theme.green.g, Theme.green.b, 0.45)
              : Qt.rgba(1, 1, 1, 0.08)

        Behavior on color { ColorAnimation { duration: 130 } }
        Behavior on border.color { ColorAnimation { duration: 180 } }

        function requestSnap() {
            if (!card.wlHandle || card.rearming) return
            if (shot.hasContent) {
                shot.captureFrame()
            } else {
                // Re-arm captureSource if an earlier screencopy attempt failed
                card.rearming = true
                rearmDone.restart()
            }
        }

        Timer {
            id: rearmDone
            interval: 80
            onTriggered: card.rearming = false
        }

        property string prevState: ""
        onStChanged: {
            if (prevState === "running" && (st === "waiting" || st === "idle")) {
                snapDelay.restart()
            }
            prevState = st
        }
        Component.onCompleted: prevState = st

        Timer {
            id: snapDelay
            interval: 200
            onTriggered: card.requestSnap()
        }
        // Retry quickly while no frame has arrived yet; once captured, refresh gently
        Timer {
            interval: !shot.hasContent ? 2000 : (card.st === "running" ? 4000 : 20000)
            running: rails.onTargetWs && (card.wlHandle !== null || !shot.hasContent)
            repeat: true
            onTriggered: {
                if (!card.wlHandle) {
                    Hyprland.refreshToplevels()
                    rails.toplevelRev++
                } else {
                    card.requestSnap()
                }
            }
        }

        Column {
            anchors.fill: parent
            anchors.margins: 8
            spacing: 7

            // 1. Visual activity bar on top (full bright green when live, decays as it stays still)
            Rectangle {
                width: parent.width
                height: 5
                radius: 2.5
                color: Qt.rgba(1, 1, 1, 0.08)

                Rectangle {
                    height: parent.height
                    radius: parent.radius
                    width: Math.max(8, parent.width * card.fillRatio)
                    color: card.barColor
                    opacity: card.st === "running" ? 1.0 : (card.st === "waiting" ? 0.88 : 0.65)

                    Behavior on width { NumberAnimation { duration: 400; easing.type: Easing.OutCubic } }
                    Behavior on color { ColorAnimation { duration: 300 } }
                }
            }

            // 2. Clean mini-window thumbnail (live only until first frame arrives -> ~0 % GPU)
            Rectangle {
                width: parent.width
                height: 114
                radius: 7
                clip: true
                color: "#090910"
                border.width: 1
                border.color: Qt.rgba(1, 1, 1, 0.06)

                ScreencopyView {
                    id: shot
                    anchors.fill: parent
                    captureSource: card.rearming ? null : card.wlHandle
                    live: !hasContent
                    paintCursor: false
                }

                Icon {
                    anchors.centerIn: parent
                    visible: !shot.hasContent
                    code: card.item.isTerm ? 0xF018D : 0xF05AF
                    size: 24
                    color: Theme.dim
                }
            }

            // 3. App / process name (+ subtle idle duration on the right)
            Item {
                width: parent.width
                height: 16

                Txt {
                    anchors.left: parent.left
                    anchors.right: ageTxt.visible ? ageTxt.left : parent.right
                    anchors.rightMargin: ageTxt.visible ? 6 : 0
                    anchors.verticalCenter: parent.verticalCenter
                    text: rails.displayName(card.item)
                    size: 13
                    font.weight: Font.DemiBold
                    color: Theme.fgBright
                    elide: Text.ElideRight
                }

                Txt {
                    id: ageTxt
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    visible: card.item.isTerm && card.item.idleText !== ""
                    text: card.st === "running" ? "●" : card.item.idleText
                    size: 11
                    color: card.barColor
                }
            }
        }

        MouseArea {
            id: mouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onEntered: card.requestSnap()
            onClicked: {
                if (card.addr) {
                    Hyprland.dispatch("hl.dsp.focus({ window = \"address:" + card.addr + "\" })")
                }
            }
        }
    }

    component RailWindow: PanelWindow {
        id: railWin
        required property var modelData
        required property bool isLeft
        required property var addrs

        screen: modelData
        visible: rails.onTargetWs

        anchors {
            left: railWin.isLeft
            right: !railWin.isLeft
            top: true
            bottom: true
        }
        margins.top: Theme.barHeight
        implicitWidth: rails.railWidth
        exclusiveZone: rails.onTargetWs ? rails.railWidth : 0
        color: "#0d0d16"
        WlrLayershell.namespace: "qs-siderails"
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        // Crisp 1px separator towards the center window
        Rectangle {
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.right: railWin.isLeft ? parent.right : undefined
            anchors.left: !railWin.isLeft ? parent.left : undefined
            width: 1
            color: Qt.rgba(Theme.purple.r, Theme.purple.g, Theme.purple.b, 0.20)
        }

        Flickable {
            anchors.fill: parent
            anchors.margins: 10
            contentHeight: cardCol.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: cardCol
                width: parent.width
                spacing: 10
                Repeater {
                    model: railWin.addrs
                    delegate: WindowCard {
                        required property string modelData
                        addr: modelData
                    }
                }
            }
        }
    }

    Variants {
        model: Quickshell.screens
        RailWindow {
            isLeft: true
            addrs: rails.leftAddrs
        }
    }

    Variants {
        model: Quickshell.screens
        RailWindow {
            isLeft: false
            addrs: rails.rightAddrs
        }
    }
}
