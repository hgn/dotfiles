import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland

// Minimalist left & right neighbour window rails for Workspace 3 (Aurora).
// Each card shows only:
//   1. Visual activity bar on top (full green while live, decays over time)
//   2. Window thumbnail:
//        - On-screen neighbours (intersecting monitor) capture via ScreencopyView
//          (live only until first frame arrives -> ~0 % iGPU) and cache a PNG
//          to /tmp/qs-siderails/<addr>.png via grabToImage().
//        - Outer off-screen scrolling columns (culled by Hyprland) cleanly show
//          their cached PNG snapshot so NO card stays dark!
//        - The active center window is also snapshotted into the cache while
//          focused so its thumbnail is ready the instant you scroll away.
//   3. App / process name (+ subtle idle duration on the right)
Scope {
    id: rails

    readonly property int targetWorkspace: 3
    readonly property int railWidth: 236
    readonly property string cacheDir: "/tmp/qs-siderails"
    readonly property int activeWs: Hyprland.focusedMonitor && Hyprland.focusedMonitor.activeWorkspace
                                    ? Hyprland.focusedMonitor.activeWorkspace.id : 1
    readonly property bool onTargetWs: activeWs === targetWorkspace

    property var leftAddrs: []
    property var rightAddrs: []
    property var metaByAddr: ({})
    property string activeAddr: ""
    property int toplevelRev: 0
    // Per-address cache-busting revision incremented whenever a PNG is saved
    property var cacheRevByAddr: ({})

    function normAddr(a) {
        if (!a) return ""
        return String(a).toLowerCase().replace(/^0x/, "")
    }

    function cachePathFor(addr) {
        const id = normAddr(addr)
        return id ? (cacheDir + "/" + id + ".png") : ""
    }

    function cacheUrlFor(addr, hasDiskCache) {
        const id = normAddr(addr)
        if (!id) return ""
        const rev = cacheRevByAddr[id] || 0
        if (rev === 0 && !hasDiskCache) return ""
        return "file://" + cacheDir + "/" + id + ".png?v=" + rev
    }

    function markCached(addr) {
        const id = normAddr(addr)
        if (!id) return
        const next = Object.assign({}, cacheRevByAddr)
        next[id] = (next[id] || 0) + 1
        cacheRevByAddr = next
    }

    function sameList(a, b) {
        if (!a || !b || a.length !== b.length) return false
        for (let i = 0; i < a.length; i++) {
            if (a[i] !== b[i]) return false
        }
        return true
    }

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

    // Logarithmic decay from 1.0 (active within 10s) down to 0.08 (idle >= 1h)
    function activityFill(item) {
        if (!item || !item.isTerm) return 0.14
        if (item.state === "running") return 1.0
        const s = Math.max(10, item.idleSec || 10)
        // 10s -> 0.90, 1m -> ~0.65, 5m -> ~0.42, 30m -> ~0.18, 1h+ -> 0.08
        const ratio = Math.log(s / 10.0) / Math.log(360.0)
        return Math.max(0.08, Math.min(0.90, 0.90 - ratio * 0.82))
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
                    // Reverse left so index 0 (top card) is ALWAYS the immediate next
                    // neighbour (ALT+Left), symmetric with right (ALT+Right).
                    const nextLeft = []
                    for (let i = left.length - 1; i >= 0; i--) {
                        nextLeft.push(left[i].address)
                        nextMeta[left[i].address] = left[i]
                    }
                    const nextRight = []
                    for (let i = 0; i < right.length; i++) {
                        nextRight.push(right[i].address)
                        nextMeta[right[i].address] = right[i]
                    }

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

    component WindowCard: Rectangle {
        id: card
        required property string addr
        required property int stepIndex
        required property bool isLeft
        readonly property bool isNext: stepIndex === 1
        readonly property var item: rails.metaByAddr[addr] || ({
            address: addr, class: "", title: "", isTerm: false, onScreen: false,
            state: "app", fgProc: "", idleSec: 0, idleText: ""
        })

        width: rails.railWidth - 20
        height: 176
        radius: 10

        readonly property string st: item.state || "app"
        readonly property bool isOnScreen: item.onScreen === true
        readonly property color barColor: st === "running" ? Theme.green
                                        : st === "waiting" ? Theme.yellow
                                        : st === "idle"    ? Theme.cyan
                                        : Theme.dim
        readonly property real fillRatio: rails.activityFill(item)
        readonly property var hyprTl: rails.hyprFor(addr, rails.toplevelRev)
        readonly property var wlHandle: (isOnScreen && hyprTl) ? hyprTl.wayland : null
        property bool rearming: false

        // Depth staging: immediate neighbour (#1) at full clarity, further cards step back gently
        opacity: mouse.containsMouse ? 1.0
               : isNext ? 1.0
               : stepIndex === 2 ? 0.80
               : stepIndex === 3 ? 0.68
               : 0.58

        color: mouse.containsMouse
            ? Qt.rgba(0.155, 0.135, 0.260, 1.0)
            : isNext
              ? Qt.rgba(0.105, 0.098, 0.170, 1.0)
              : Qt.rgba(0.075, 0.072, 0.120, 1.0)
        border.width: isNext ? 1.5 : 1
        border.color: mouse.containsMouse
            ? Qt.rgba(Theme.purple.r, Theme.purple.g, Theme.purple.b, 0.85)
            : isNext
              ? Qt.rgba(Theme.purple.r, Theme.purple.g, Theme.purple.b, 0.72)
              : st === "running"
                ? Qt.rgba(Theme.green.r, Theme.green.g, Theme.green.b, 0.36)
                : Qt.rgba(1, 1, 1, 0.07)

        Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        Behavior on color { ColorAnimation { duration: 150 } }
        Behavior on border.color { ColorAnimation { duration: 180 } }

        function saveSnapshot() {
            if (!shot.hasContent || !card.addr) return
            const path = rails.cachePathFor(card.addr)
            if (!path) return
            shot.grabToImage(function(res) {
                if (res && res.saveToFile(path)) {
                    rails.markCached(card.addr)
                }
            }, Qt.size(220, 126))
        }

        function requestSnap() {
            if (!card.isOnScreen || !card.wlHandle || card.rearming) return
            if (shot.hasContent) {
                shot.captureFrame()
                saveDelay.restart()
            } else {
                card.rearming = true
                rearmDone.restart()
            }
        }

        Timer {
            id: rearmDone
            interval: 80
            onTriggered: card.rearming = false
        }
        Timer {
            id: saveDelay
            interval: 220
            onTriggered: card.saveSnapshot()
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
        Timer {
            interval: !shot.hasContent ? 2000 : (card.st === "running" ? 4000 : 15000)
            running: rails.onTargetWs && card.isOnScreen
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

            // 1. Visual activity bar on top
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

            // 2. Window thumbnail: live on-demand ScreencopyView when on-screen,
            //    seamless cached PNG fallback when scrolled far off-screen.
            Rectangle {
                width: parent.width
                height: 114
                radius: 7
                clip: true
                color: "#090910"
                border.width: 1
                border.color: Qt.rgba(1, 1, 1, 0.06)

                Image {
                    id: cachedImg
                    anchors.fill: parent
                    fillMode: Image.PreserveAspectCrop
                    cache: false
                    asynchronous: true
                    source: rails.cacheUrlFor(card.addr, card.item.hasCache === true)
                    visible: status === Image.Ready && (!card.isOnScreen || !shot.hasContent)
                }

                ScreencopyView {
                    id: shot
                    anchors.fill: parent
                    captureSource: (card.isOnScreen && !card.rearming) ? card.wlHandle : null
                    live: card.isOnScreen && !hasContent
                    paintCursor: false
                    visible: card.isOnScreen && hasContent
                    onHasContentChanged: {
                        if (hasContent) saveDelay.restart()
                    }
                }

                Icon {
                    anchors.centerIn: parent
                    visible: !shot.visible && !cachedImg.visible
                    code: card.item.isTerm ? 0xF018D : 0xF05AF
                    size: 24
                    color: Theme.dim
                }

                // Subtle step distance badge on the inner corner facing the main window
                Rectangle {
                    anchors.top: parent.top
                    anchors.right: card.isLeft ? parent.right : undefined
                    anchors.left: !card.isLeft ? parent.left : undefined
                    anchors.margins: 5
                    height: 22
                    width: stepTxt.implicitWidth + 12
                    radius: 6
                    color: card.isNext
                        ? Qt.rgba(0.11, 0.09, 0.20, 0.92)
                        : Qt.rgba(0.05, 0.05, 0.09, 0.78)
                    border.width: 1
                    border.color: card.isNext
                        ? Qt.rgba(Theme.purple.r, Theme.purple.g, Theme.purple.b, 0.75)
                        : Qt.rgba(1, 1, 1, 0.10)

                    Txt {
                        id: stepTxt
                        anchors.centerIn: parent
                        size: 12
                        font.weight: card.isNext ? Font.Bold : Font.Medium
                        color: card.isNext ? Theme.purple : Qt.rgba(0.75, 0.79, 0.96, 0.72)
                        text: card.isNext
                            ? (card.isLeft ? "◀ 1" : "1 ▶")
                            : String(card.stepIndex)
                    }
                }
            }

            // 3. App / process name (+ subtle idle duration on the right)
            Item {
                width: parent.width
                height: 28

                Txt {
                    anchors.left: parent.left
                    anchors.right: ageTxt.visible ? ageTxt.left : parent.right
                    anchors.rightMargin: ageTxt.visible ? 6 : 0
                    anchors.verticalCenter: parent.verticalCenter
                    text: rails.displayName(card.item)
                    size: 21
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
                    size: 16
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
        // Permanent side margins are reserved per-workspace via Hyprland's
        // workspace_rule (gaps_out on WS 3), so toggling visible never changes
        // exclusiveZone or triggers SIGWINCH redraws on workspace switches.
        exclusiveZone: 0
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

        // Hidden tiny grabber in the left rail that periodically snapshots the
        // currently active center window into /tmp/qs-siderails/<addr>.png so
        // its thumbnail is already cached when it later scrolls 2+ columns away.
        Item {
            visible: railWin.isLeft && rails.onTargetWs && rails.activeAddr !== ""
            width: 220
            height: 126
            opacity: 0.001
            z: -10

            readonly property var activeTl: rails.hyprFor(rails.activeAddr, rails.toplevelRev)
            readonly property var activeWl: activeTl ? activeTl.wayland : null

            ScreencopyView {
                id: activeShot
                anchors.fill: parent
                captureSource: parent.activeWl
                live: parent.visible && parent.activeWl !== null && !hasContent
                paintCursor: false
                onHasContentChanged: {
                    if (hasContent) activeSaveDelay.restart()
                }
            }

            Connections {
                target: rails
                function onActiveAddrChanged() {
                    if (rails.onTargetWs && rails.activeAddr !== "") {
                        activeSnapTimer.restart()
                    }
                }
            }

            Timer {
                id: activeSaveDelay
                interval: 180
                onTriggered: {
                    if (!activeShot.hasContent || !rails.activeAddr) return
                    const targetAddr = rails.activeAddr
                    const path = rails.cachePathFor(targetAddr)
                    if (!path) return
                    activeShot.grabToImage(function(res) {
                        if (res && res.saveToFile(path)) {
                            rails.markCached(targetAddr)
                        }
                    }, Qt.size(220, 126))
                }
            }

            Timer {
                id: activeSnapTimer
                interval: 3500
                running: railWin.isLeft && rails.onTargetWs && rails.activeAddr !== ""
                repeat: true
                triggeredOnStart: true
                onTriggered: {
                    if (activeShot.hasContent) {
                        activeShot.captureFrame()
                        activeSaveDelay.restart()
                    }
                }
            }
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
                        required property int index
                        addr: modelData
                        stepIndex: index + 1
                        isLeft: railWin.isLeft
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
