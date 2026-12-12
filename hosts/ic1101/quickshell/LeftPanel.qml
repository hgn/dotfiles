import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Widgets

// Left docked amethyst glass panel: numbered dark workspace circles with bright
// amethyst active pill + real active application icon, name and subtle title.
Panel {
    id: root
    dockLeft: true
    spacing: 8

    readonly property var kanji: ["一", "二", "三", "四", "五", "六", "七", "八", "九", "十"]

    function dispatch(lua) { Hyprland.dispatch(lua) }

    function entryFor(cls) {
        if (!cls) return null
        const low = cls.toLowerCase()
        const apps = DesktopEntries.applications.values
        let hit = apps.find(e => e.id && e.id.toLowerCase() === low)
               || apps.find(e => e.startupClass && e.startupClass.toLowerCase() === low)
               || apps.find(e => e.name && e.name.toLowerCase() === low)
               || apps.find(e => e.id && e.id.toLowerCase().endsWith("." + low))
        return hit || null
    }

    function iconSrcFor(cls, entry) {
        const candidates = []
        if (entry && entry.icon) candidates.push(entry.icon)
        if (cls) {
            candidates.push(cls)
            candidates.push(cls.toLowerCase())
        }
        for (const c of candidates) {
            if (!c) continue
            if (c.startsWith("/")) return "file://" + c
            if (Quickshell.hasThemeIcon(c)) return Quickshell.iconPath(c)
        }
        return ""
    }

    function appDisplayName(cls, entry) {
        if (entry && entry.name) return entry.name
        if (!cls) return ""
        const base = cls.includes(".") ? cls.split(".").pop() : cls
        return base.charAt(0).toUpperCase() + base.slice(1)
    }

    // Workspaces: all 7 themed rooms always visible.
    // Underneath each kanji: up to 5 dots showing open apps (left-to-right order),
    // with the active window highlighted as a bright pill.
    Item {
        id: ws
        readonly property var list: Hyprland.workspaces.values
        readonly property int active: Hyprland.focusedMonitor && Hyprland.focusedMonitor.activeWorkspace
                                      ? Hyprland.focusedMonitor.activeWorkspace.id : 1
        readonly property int count: Math.max(7, active, ...list.map(w => w.id).filter(i => i > 0 && i <= 10))
        readonly property string activeAddr: Hyprland.activeToplevel && Hyprland.activeToplevel.address
                                             ? String(Hyprland.activeToplevel.address).toLowerCase() : ""
        property int tlRev: 0

        function sortedToplevels(info, _rev) {
            if (!info || !info.toplevels) return []
            const arr = []
            const vals = info.toplevels.values
            for (let i = 0; i < vals.length; i++) {
                const t = vals[i]
                if (t) arr.push(t)
            }
            arr.sort((a, b) => {
                const ax = (a.lastIpcObject && a.lastIpcObject.at) ? a.lastIpcObject.at[0] : 0
                const bx = (b.lastIpcObject && b.lastIpcObject.at) ? b.lastIpcObject.at[0] : 0
                if (ax !== bx) return ax - bx
                const ay = (a.lastIpcObject && a.lastIpcObject.at) ? a.lastIpcObject.at[1] : 0
                const by = (b.lastIpcObject && b.lastIpcObject.at) ? b.lastIpcObject.at[1] : 0
                if (ay !== by) return ay - by
                return String(a.address || "").localeCompare(String(b.address || ""))
            })
            return arr
        }

        Component.onCompleted: {
            Hyprland.refreshToplevels()
            tlRefreshTimer.restart()
        }

        Timer {
            id: tlRefreshTimer
            interval: 90
            onTriggered: ws.tlRev++
        }

        Connections {
            target: Hyprland
            function onActiveToplevelChanged() {
                Hyprland.refreshToplevels()
                ws.tlRev++
                tlRefreshTimer.restart()
            }
            function onRawEvent(ev) {
                const n = ev.name
                if (n === "openwindow" || n === "closewindow" || n === "movewindow"
                    || n === "movewindowv2" || n === "activewindow" || n === "activewindowv2"
                    || n === "workspace" || n === "fullscreen" || n === "changefloatingmode") {
                    Hyprland.refreshToplevels()
                    ws.tlRev++
                    tlRefreshTimer.restart()
                }
            }
        }

        implicitWidth: wsRow.implicitWidth + 6
        implicitHeight: Theme.barHeight - 8
        anchors.verticalCenter: parent.verticalCenter

        Row {
            id: wsRow
            anchors.centerIn: parent
            spacing: 5

            Repeater {
                model: ws.count

                Item {
                    id: slot
                    required property int index
                    readonly property int wid: index + 1
                    readonly property bool isActive: wid === ws.active
                    readonly property var info: ws.list.find(w => w.id === wid)
                    readonly property var apps: ws.sortedToplevels(info, ws.tlRev)
                    readonly property int appCount: apps.length
                    readonly property int dotCount: Math.min(5, appCount)
                    readonly property int activeIdx: {
                        if (!isActive || !ws.activeAddr || appCount === 0) return -1
                        for (let i = 0; i < appCount; i++) {
                            if (String(apps[i].address || "").toLowerCase() === ws.activeAddr) return i
                        }
                        return -1
                    }
                    readonly property int activeDot: {
                        if (activeIdx < 0 || dotCount === 0) return -1
                        if (appCount <= 5) return activeIdx
                        return Math.round(activeIdx * 4 / (appCount - 1))
                    }
                    readonly property bool occupied: appCount > 0
                    readonly property bool isUrgent: info !== undefined && info.urgent

                    anchors.verticalCenter: parent.verticalCenter
                    width: 30
                    height: ws.implicitHeight

                    Rectangle {
                        id: btn
                        anchors.top: parent.top
                        anchors.topMargin: 1
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 30
                        height: 22
                        radius: 7
                        color: slot.isActive ? Qt.rgba(0.05, 0.04, 0.10, 0.88)
                             : slot.isUrgent ? Qt.rgba(Theme.red.r, Theme.red.g, Theme.red.b, 0.25)
                             : wsMouse.containsMouse ? Qt.rgba(0.18, 0.16, 0.28, 0.92)
                             : slot.occupied ? Qt.rgba(0.09, 0.08, 0.15, 0.86)
                             : Qt.rgba(0.06, 0.055, 0.11, 0.62)
                        border.width: 1
                        border.color: slot.isActive ? Qt.rgba(Theme.purple.r, Theme.purple.g, Theme.purple.b, 0.55)
                                    : slot.isUrgent ? Theme.red
                                    : wsMouse.containsMouse ? Qt.rgba(Theme.purple.r, Theme.purple.g, Theme.purple.b, 0.45)
                                    : slot.occupied ? Qt.rgba(Theme.purple.r, Theme.purple.g, Theme.purple.b, 0.28)
                                    : Qt.rgba(1, 1, 1, 0.06)

                        Behavior on color { ColorAnimation { duration: 150 } }
                        Behavior on border.color { ColorAnimation { duration: 150 } }

                        // Bright amethyst inner badge for the active workspace
                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: 2
                            radius: 5
                            opacity: slot.isActive ? 1 : 0
                            visible: opacity > 0
                            Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                            color: "#c4a7f7"
                            gradient: Gradient {
                                orientation: Gradient.Horizontal
                                GradientStop { position: 0.0; color: "#cdb4fb" }
                                GradientStop { position: 1.0; color: Theme.purple }
                            }
                        }

                        Txt {
                            anchors.centerIn: parent
                            text: root.kanji[slot.index] || String(slot.wid)
                            font.family: Theme.font
                            size: slot.isActive ? 14 : 13
                            font.weight: slot.isActive ? Font.Bold : (slot.occupied ? Font.SemiBold : Font.Medium)
                            color: slot.isActive ? "#13111c"
                                 : slot.isUrgent ? Theme.red
                                 : wsMouse.containsMouse ? Theme.fgBright
                                 : slot.occupied ? Qt.rgba(0.75, 0.79, 0.96, 0.80)
                                 : Qt.rgba(0.45, 0.49, 0.66, 0.54)
                            Behavior on color { ColorAnimation { duration: 150 } }
                        }
                    }

                    // Per-workspace open app dots (capped at 5; active app = bright pill)
                    Row {
                        anchors.top: btn.bottom
                        anchors.topMargin: 2
                        anchors.horizontalCenter: parent.horizontalCenter
                        height: 6
                        spacing: 2
                        visible: slot.dotCount > 0

                        Repeater {
                            model: slot.dotCount

                            Rectangle {
                                required property int index
                                readonly property bool isCurrent: slot.isActive && index === slot.activeDot
                                anchors.verticalCenter: parent.verticalCenter
                                width: isCurrent ? 9 : 4
                                height: isCurrent ? 5 : 4
                                radius: height / 2
                                color: isCurrent ? "#c084fc"
                                     : slot.isActive ? "#7f87b2"
                                     : "#9d86d4"

                                Behavior on width { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                                Behavior on height { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                                Behavior on color { ColorAnimation { duration: 150 } }
                            }
                        }
                    }

                    MouseArea {
                        id: wsMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.dispatch("hl.dsp.focus({ workspace = " + slot.wid + " })")
                    }
                }
            }
        }

        WheelHandler {
            onWheel: e => root.dispatch("hl.dsp.focus({ workspace = \"" + (e.angleDelta.y > 0 ? "e-1" : "e+1") + "\" })")
        }
    }

    // Subtle divider between workspaces and active app
    Rectangle {
        readonly property var tl: Hyprland.activeToplevel
        readonly property bool hasApp: tl !== null && tl.workspace && tl.workspace.id === ws.active
        visible: hasApp
        width: 1
        height: 18
        anchors.verticalCenter: parent.verticalCenter
        color: Qt.rgba(Theme.purple.r, Theme.purple.g, Theme.purple.b, 0.28)
    }

    // Active app: real theme icon + bright app name + subtle window title
    Row {
        id: activeApp
        readonly property var tl: Hyprland.activeToplevel
        readonly property bool here: tl !== null && tl.workspace && tl.workspace.id === ws.active
        readonly property string cls: here && tl.lastIpcObject && tl.lastIpcObject.class
                                      ? tl.lastIpcObject.class : ""
        readonly property var entry: here ? root.entryFor(cls) : null
        readonly property string iconSrc: here ? root.iconSrcFor(cls, entry) : ""
        readonly property string appName: here ? root.appDisplayName(cls, entry) : ""
        readonly property string rawTitle: here && tl.title ? tl.title : ""
        readonly property string subTitle: {
            if (!rawTitle) return ""
            if (!appName) return rawTitle
            if (rawTitle.toLowerCase() === appName.toLowerCase()) return ""
            return rawTitle
        }

        visible: here && (appName !== "" || rawTitle !== "")
        anchors.verticalCenter: parent.verticalCenter
        spacing: 7
        rightPadding: 6

        Item {
            width: 19
            height: 19
            anchors.verticalCenter: parent.verticalCenter

            IconImage {
                id: appImg
                anchors.fill: parent
                source: activeApp.iconSrc
                asynchronous: true
                visible: activeApp.iconSrc !== "" && status === Image.Ready
            }
            Icon {
                anchors.centerIn: parent
                code: 0xF05AF
                size: 16
                color: Theme.purple
                visible: !appImg.visible
            }
        }

        Txt {
            visible: activeApp.appName !== ""
            text: activeApp.appName
            color: Theme.fgBright
            size: Theme.fontSize - 1
            font.weight: Font.SemiBold
            anchors.verticalCenter: parent.verticalCenter
        }

        Txt {
            visible: activeApp.appName !== "" && activeApp.subTitle !== ""
            text: "·"
            color: Theme.dim
            size: Theme.fontSize - 1
            anchors.verticalCenter: parent.verticalCenter
        }

        Txt {
            visible: activeApp.subTitle !== ""
            text: activeApp.subTitle
            color: Qt.rgba(0.75, 0.79, 0.96, 0.68)
            size: Theme.fontSize - 2
            font.weight: Font.Normal
            width: Math.min(implicitWidth, 240)
            anchors.verticalCenter: parent.verticalCenter
        }
    }
}
