import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import "../../../reusables"
import "../../../"
import "../../"
import "../../WorkspaceGroups.js" as WorkspaceGroups

BarFaceBase {
    id: root

    readonly property color moduleAccent: themeAccent("workspaces")

    readonly property string myOutput: (barWindow && barWindow.screen && barWindow.screen.name) ? barWindow.screen.name : ""

    SubscriptionGate {
        target: Compositor
        wanted: root.moduleActive
    }

    property string workspacesStyle: {
        let dummy = configRevision;
        if (module && module.variant) return module.variant;
        return String(readSetting("workspacesStyle", "workspaces.style", "pills"));
    }

    // Display count, independent of the group. When "follows count" is off the bar
    // shows what this monitor is configured to show, keyed by screen name the same
    // way the display settings key their per-monitor scale. A missing entry falls
    // through to the shared count, so unplugging a screen only ever costs the
    // override, never the block layout - that one lives in groupSize.
    readonly property var displayPerMonitor: {
        let dummy = configRevision;
        let bs = (typeof Config !== "undefined" && Config.rawSettings) ? Config.rawSettings.bar : null;
        return (bs && bs.workspaceDisplayPerMonitor) ? bs.workspaceDisplayPerMonitor : ({});
    }

    readonly property bool displayFollowsCount: {
        let dummy = configRevision;
        let bs = (typeof Config !== "undefined" && Config.rawSettings) ? Config.rawSettings.bar : null;
        return !(bs && bs.workspaceDisplayFollowsCount === false);
    }

    readonly property int displayOverride: {
        if (displayFollowsCount) return -1;
        if (!barWindow || !barWindow.screen) return -1;
        let v = displayPerMonitor[barWindow.screen.name];
        if (v === undefined || v === null) return -1;
        return Math.max(2, Math.min(10, v));
    }

    property int baseWorkspaceCount: {
        let dummy = configRevision;
        if (displayOverride > 0) return displayOverride;
        if (typeof Config !== "undefined" && Config.rawSettings) {
            if (Config.rawSettings.bar && Config.rawSettings.bar.workspaceCount !== undefined) {
                return Math.max(2, Math.min(10, Config.rawSettings.bar.workspaceCount));
            }
            if (Config.rawSettings.general && Config.rawSettings.general.workspaceCount !== undefined) {
                return Math.max(2, Math.min(10, Config.rawSettings.general.workspaceCount));
            }
            if (Config.rawSettings.workspaceCount !== undefined) {
                return Math.max(2, Math.min(10, Config.rawSettings.workspaceCount));
            }
        }
        return 8;
    }

    readonly property var workspacesSettings: {
        let dummy = configRevision;
        if (typeof Config !== "undefined" && Config.rawSettings && Config.rawSettings.bar && Config.rawSettings.bar.workspaces)
            return Config.rawSettings.bar.workspaces;
        return {};
    }

    readonly property bool perMonitorNumbering: Compositor.supportsPerMonitorWorkspaceNumbering && !groupsActive && workspacesSettings.perMonitorNumbering === true
    readonly property var monitorBlock: {
        let m = workspacesSettings.monitors;
        return (perMonitorNumbering && m && m[myOutput]) ? m[myOutput] : null;
    }
    readonly property int blockSize: {
        let n = monitorBlock ? Math.floor(Number(monitorBlock.count)) : 0;
        return n >= 1 ? n : 0;
    }
    readonly property int hyprBase: {
        let n = monitorBlock ? Math.floor(Number(monitorBlock.first)) : 0;
        return (blockSize > 0 && n >= 1) ? n - 1 : 0;
    }

    property int activeIndex: {
        let rev = Compositor.workspacesRevision;
        if (rev < 0) return -1;
        let idx = Compositor.activeWorkspaceIndexFor(myOutput);
        if (idx < 0) return -1;
        if (groupsActive) {
            // Compositor reports this monitor's own active workspace, so an
            // unfocused screen keeps showing where it stands.
            idx -= groupOffset;
            return (idx >= 0 && idx < groupSize) ? idx : -1;
        }
        if (perMonitorNumbering) {
            idx -= hyprBase;
            if (blockSize > 0 && idx >= blockSize) return -1;
        }
        return idx >= 0 ? idx : -1;
    }

    // The block size, shared by every bar and by qs_manager.sh. Deliberately not
    // baseWorkspaceCount: that one is per-bar and purely visual (the side bar has
    // its own sideWorkspaceCount), so using it as the stride would let a vertical
    // bar address a different block than the keybinds and the horizontal bar.
    readonly property int groupSize: {
        let dummy = configRevision;
        if (typeof Config !== "undefined" && Config.rawSettings) {
            if (Config.rawSettings.bar && Config.rawSettings.bar.workspaceCount !== undefined) {
                return Math.max(2, Math.min(10, Config.rawSettings.bar.workspaceCount));
            }
            if (Config.rawSettings.general && Config.rawSettings.general.workspaceCount !== undefined) {
                return Math.max(2, Math.min(10, Config.rawSettings.general.workspaceCount));
            }
            if (Config.rawSettings.workspaceCount !== undefined) {
                return Math.max(2, Math.min(10, Config.rawSettings.workspaceCount));
            }
        }
        return 8;
    }

    // Workspaces split into one block of baseWorkspaceCount per monitor (1-N,
    // N+1-2N, ...). Without this, a bar on the second monitor never lights up and
    // switching on the primary makes both bars look like they moved.
    property bool workspaceGroupsPerMonitor: {
        let dummy = configRevision;
        return (typeof Config !== "undefined" && Config.rawSettings && Config.rawSettings.bar)
            ? (Config.rawSettings.bar.workspaceGroupsPerMonitor === true) : false;
    }

    // The stride is the configured count, not the grown one: workspaceCount can
    // expand past it to show an out-of-range workspace, and a moving stride would
    // shift every other monitor's block along with it.
    // Hyprland only: the other compositors track their own active index and
    // dispatch plain numbers, so an offset would desync the pills from focus.
    readonly property bool groupsActive: workspaceGroupsPerMonitor && Compositor.name === "hyprland"

    readonly property int groupOffset: {
        if (!groupsActive) return 0;
        if (!barWindow || !barWindow.screen) return 0;
        // Ordered left to right, y breaking ties so stacked screens keep a stable
        // order. Matched by name rather than by x, because two screens can sit at
        // the same coordinate and would otherwise both claim the first group.
        let ordered = Quickshell.screens.map(sc => sc).sort((a, b) => (a.x - b.x) || (a.y - b.y));
        let i = ordered.findIndex(sc => sc.name === barWindow.screen.name);
        return (i < 0 ? 0 : i) * groupSize;
    }

    // Growth is capped at the group with per-monitor groups on: a workspace past
    // it belongs to another monitor, so growing further would render that
    // monitor's ids here. Inside the group it still grows, which is what lets a
    // bar display fewer workspaces than the block actually spans.
    property int workspaceCount: {
        let rev = Compositor.workspacesRevision;
        if (rev < 0) return 2;
        if (groupsActive) {
            // Compositor.workspaceCountFor grows on absolute ids, which would
            // count the other monitors' blocks; grow inside our own block instead.
            let count = baseWorkspaceCount;
            let act = activeIndex;
            if (act >= count) count = act + 1;
            for (let i = count; i < groupSize; i++) {
                if (Compositor.isWorkspaceOccupied(myOutput, groupOffset + i)) count = i + 1;
            }
            return Math.max(2, Math.min(count, groupSize));
        }
        let count = Compositor.workspaceCountFor(myOutput, baseWorkspaceCount);
        if (blockSize > 0) count = Math.min(count, blockSize);
        return Math.max(2, count);
    }

    readonly property ListModel slotModel: ListModel {}

    function syncSlots() {
        while (slotModel.count < workspaceCount) slotModel.append({ slot: slotModel.count });
        while (slotModel.count > workspaceCount) slotModel.remove(slotModel.count - 1);
    }

    onWorkspaceCountChanged: syncSlots()
    Component.onCompleted: syncSlots()

    property bool hideEmptyWorkspaces: Boolean(readSetting("hideEmptyWorkspaces", "", false))

    function isOccupied(index) {
        let rev = Compositor.workspacesRevision;
        if (rev < 0) return false;
        return Compositor.isWorkspaceOccupied(myOutput, (perMonitorNumbering ? hyprBase : 0) + groupOffset + index);
    }

    function isShown(index) {
        if (!hideEmptyWorkspaces) return true;
        return index === activeIndex || isOccupied(index);
    }

    readonly property var shownIndices: {
        let rev = Compositor.workspacesRevision;
        if (rev < 0) return [];
        let _a = activeIndex;
        let _c = workspaceCount;
        let _h = hideEmptyWorkspaces;
        let ids = [];
        for (let i = 0; i < _c; i++) {
            if (isShown(i)) ids.push(i);
        }
        return ids;
    }
    readonly property int shownCount: shownIndices.length

    function focusWorkspace(index) {
        if (groupsActive && barWindow && barWindow.screen) {
            // Bring the workspace to this bar's screen if it lives on another
            // one, instead of letting focus jump there (WorkspaceGroups.js).
            let names = Quickshell.screens.map(sc => sc)
                .sort((a, b) => (a.x - b.x) || (a.y - b.y))
                .map(sc => String(sc.name));
            Hyprland.dispatch(WorkspaceGroups.switchLua(names, groupSize, barWindow.screen.name, groupOffset + index + 1, "focus"));
            return;
        }
        Compositor.focusWorkspace(myOutput, (perMonitorNumbering ? hyprBase : 0) + index);
    }

    property real targetLength: (moduleActive && workspaceCount > 0 && faceLoader.item) ? (isVertical ? faceLoader.item.implicitHeight : faceLoader.item.implicitWidth) + s(isCompact ? 18 : 22) : 0
    implicitWidth: isVertical ? (parent ? parent.width : 0) : targetLength
    implicitHeight: isVertical ? targetLength : (parent ? parent.height : 0)

    WheelStepper {
        id: wsWheel
        threshold: 120
        resetInterval: 200
        onStepped: delta => {
            if (root.workspaceCount <= 1) return;
            if (root.perMonitorNumbering || root.groupsActive) {
                let cur = root.activeIndex;
                let nextIndex = cur < 0
                    ? (delta > 0 ? (root.workspaceCount - 1) : 0)
                    : (delta > 0 ? ((cur - 1 + root.workspaceCount) % root.workspaceCount) : ((cur + 1) % root.workspaceCount));
                if (nextIndex !== root.activeIndex) {
                    root.focusWorkspace(nextIndex);
                }
            } else {
                Compositor.stepWorkspace(root.myOutput, -delta, root.workspaceCount);
            }
        }
    }

    MouseArea {
        id: wsScrollArea
        anchors.fill: parent
        z: 10
        acceptedButtons: Qt.NoButton
        cursorShape: Qt.PointingHandCursor
        onWheel: wheel => wsWheel.feed(wheel.angleDelta.y)
    }

    Loader {
        id: faceLoader
        z: 2
        anchors.left: root.isVertical ? undefined : parent.left
        anchors.leftMargin: root.isVertical ? 0 : s(isCompact ? 18 : 22) / 2
        anchors.verticalCenter: root.isVertical ? undefined : parent.verticalCenter
        anchors.top: root.isVertical ? parent.top : undefined
        anchors.topMargin: root.isVertical ? s(isCompact ? 18 : 22) / 2 : 0
        anchors.horizontalCenter: root.isVertical ? parent.horizontalCenter : undefined
        source: BarModuleRegistry.variantFaceFile("workspaces", root.workspacesStyle)
        onLoaded: {
            if (item) item.widget = root;
        }
    }

    Binding {
        target: faceLoader.item
        property: "widget"
        value: root
    }
}
