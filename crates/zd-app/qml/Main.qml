import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs
import com.zd.photos

// Library window: drives sidebar on the left, photo grid on the right, scan progress at the
// bottom. Dark, Google-Photos-like colours; Dolphin-like resizable thumbnails.
ApplicationWindow {
    id: win
    width: 1360
    height: 860
    visible: true
    title: "ZD-Photos"
    color: "#1f1f1f"

    readonly property color ink: "#e3e3e3"
    readonly property color quiet: "#a8a8a8"
    readonly property color accent: "#a8c7fa"   // Google Photos' light blue on dark
    readonly property color panel: "#191919"

    palette {
        window: "#1f1f1f"
        windowText: "#e3e3e3"
        base: "#2a2a2a"
        text: "#e3e3e3"
        button: "#303030"
        buttonText: "#e3e3e3"
        highlight: "#a8c7fa"
        highlightedText: "#062e6f"
        mid: "#444444"
        dark: "#a8c7fa"
        light: "#3a3a3a"
        toolTipBase: "#303030"
        toolTipText: "#e3e3e3"
    }

    Library {
        id: library
        Component.onCompleted: {
            refresh()
            // Developer convenience: `zd-photos --scan <folder>` starts a scan on launch.
            const args = Qt.application.arguments
            const i = args.indexOf("--scan")
            if (i >= 0 && i + 1 < args.length)
                scanFolder(Qt.resolvedUrl("file://" + args[i + 1]).toString())
            // `--view <n>` opens the viewer on the n-th photo (and `--info` its info panel).
            const v = args.indexOf("--view")
            if (v >= 0 && v + 1 < args.length) {
                viewer.openAt(parseInt(args[v + 1]))
                viewer.infoOpen = args.indexOf("--info") >= 0
            }
        }
        // Rebuild the grid but keep her place, so photos appearing during a scan don't
        // throw the view back to the top.
        onRevisionChanged: {
            const y = grid.contentY
            grid.model = 0
            grid.model = library.count
            grid.contentY = Math.min(y, Math.max(0, grid.contentHeight - grid.height))
        }
    }

    // Full-screen viewer, above everything (header and footer included).
    Viewer {
        id: viewer
        parent: Overlay.overlay
        anchors.fill: parent
        library: library
        onClosed: (index) => {
            grid.positionViewAtIndex(index, GridView.Contain)
            grid.forceActiveFocus()
        }
    }

    FolderDialog {
        id: folderDialog
        title: "Choose a folder of photos"
        onAccepted: library.scanFolder(selectedFolder.toString())
    }

    // ---- rename a drive
    Dialog {
        id: renameDialog
        property int volumeId: -1
        title: "Rename drive"
        modal: true
        anchors.centerIn: parent
        standardButtons: Dialog.Ok | Dialog.Cancel
        TextField {
            id: renameField
            width: 300
            selectByMouse: true
            onAccepted: renameDialog.accept()
        }
        onAccepted: library.renameVolume(volumeId, renameField.text)
        function openFor(id, current) {
            volumeId = id
            renameField.text = current
            open()
            renameField.selectAll()
            renameField.forceActiveFocus()
        }
    }

    // ---- scanning a cloud drive downloads everything: confirm first
    Dialog {
        id: cloudDialog
        property int volumeId: -1
        title: "Scan a cloud drive?"
        modal: true
        anchors.centerIn: parent
        standardButtons: Dialog.Yes | Dialog.No
        Label {
            width: 380
            wrapMode: Text.WordWrap
            text: "This drive keeps its files online. Scanning it makes your computer download every photo on it, which can take a long time and use a lot of disk space."
        }
        onAccepted: library.scanVolume(volumeId)
    }

    Menu {
        id: driveMenu
        property int volumeId: -1
        property string label: ""
        property string kind: ""
        property bool online: false
        MenuItem {
            text: "Rename\u2026"
            onTriggered: renameDialog.openFor(driveMenu.volumeId, driveMenu.label)
        }
        MenuItem {
            text: "Scan this drive"
            enabled: driveMenu.online && !library.scanning
            onTriggered: driveMenu.kind === "cloud"
                ? (cloudDialog.volumeId = driveMenu.volumeId, cloudDialog.open())
                : library.scanVolume(driveMenu.volumeId)
        }
    }

    header: ToolBar {
        background: Rectangle { color: "#1f1f1f" }
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 16
            anchors.rightMargin: 16
            spacing: 12

            Label {
                text: "ZD-Photos"
                color: win.ink
                font.pixelSize: 20
                font.weight: Font.Medium
                Layout.preferredWidth: 212
            }
            Label {
                text: library.viewTitle
                color: win.ink
                font.pixelSize: 16
                elide: Text.ElideRight
                Layout.fillWidth: true
            }
            Label { text: "Size"; color: win.quiet; font.pixelSize: 13 }
            Slider {
                id: sizeSlider
                from: 96; to: 400; value: 180
                Layout.preferredWidth: 160
            }
            Button {
                text: "Refresh drives"
                enabled: !library.scanning
                onClicked: library.refresh()
            }
            Button {
                text: "Add folder\u2026"
                enabled: !library.scanning
                onClicked: folderDialog.open()
            }
        }
    }

    footer: Rectangle {
        color: win.panel
        height: 40
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 16
            anchors.rightMargin: 16
            spacing: 12
            Label {
                visible: !library.scanning
                text: library.status
                color: win.quiet
                font.pixelSize: 13
                elide: Text.ElideRight
                Layout.fillWidth: true
            }
            Label {
                visible: library.scanning
                text: library.progressPhase === "finding"
                    ? "Looking for photos\u2026 " + library.progressDone.toLocaleString(Qt.locale(), "f", 0) + " found"
                    : library.progressPhase === "checking"
                    ? "Checking photos already in your library: " + library.progressDone.toLocaleString(Qt.locale(), "f", 0)
                      + " of " + library.progressTotal.toLocaleString(Qt.locale(), "f", 0)
                    : "Adding photos: " + library.progressDone.toLocaleString(Qt.locale(), "f", 0)
                      + " of " + library.progressTotal.toLocaleString(Qt.locale(), "f", 0)
                color: win.ink
                font.pixelSize: 13
            }
            ProgressBar {
                visible: library.scanning
                Layout.fillWidth: true
                indeterminate: library.progressPhase === "finding" || library.progressTotal === 0
                from: 0
                to: Math.max(1, library.progressTotal)
                value: library.progressDone
            }
            Label {
                visible: library.scanning
                text: library.progressFile
                color: win.quiet
                font.pixelSize: 12
                elide: Text.ElideMiddle
                Layout.preferredWidth: 220
            }
            Button {
                visible: library.scanning
                text: "Stop"
                onClicked: library.cancelScan()
            }
        }
    }

    RowLayout {
        anchors.fill: parent
        spacing: 0

        // ---------------------------------------------------------------- sidebar
        Rectangle {
            Layout.preferredWidth: 240
            Layout.fillHeight: true
            color: win.panel

            ColumnLayout {
                anchors.fill: parent
                anchors.topMargin: 8
                spacing: 0

                SidebarRow {
                    Layout.fillWidth: true
                    Layout.leftMargin: 8
                    Layout.rightMargin: 8
                    glyph: "\u25A6"
                    label: "All photos"
                    selected: library.selectedVolume === -1
                    online: true
                    onClicked: library.selectVolume(-1)
                }

                Label {
                    text: "DRIVES"
                    color: win.quiet
                    font.pixelSize: 11
                    font.letterSpacing: 1
                    Layout.topMargin: 16
                    Layout.leftMargin: 20
                    Layout.bottomMargin: 4
                }

                ListView {
                    id: driveList
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    model: library.volumeCount
                    Connections {
                        target: library
                        function onRevisionChanged() { driveList.model = 0; driveList.model = library.volumeCount }
                    }
                    delegate: SidebarRow {
                        required property int index
                        readonly property int vid: library.volumeId(index)
                        readonly property string kind: library.volumeKind(index)
                        x: 8
                        width: driveList.width - 16
                        glyph: kind === "home" ? "\u2302" : kind === "cloud" ? "\u2601" : kind === "card" ? "\u25A3"
                             : kind === "network" ? "\u21C4" : kind === "internal" ? "\u25A4" : "\u25AD"
                        readonly property string name: library.volumeLabel(index)
                        readonly property string letter: library.volumeLetter(index)
                        label: letter !== "" ? name + " (" + letter + ")" : name
                        detail: library.volumePhotos(index) > 0 ? library.volumePhotos(index).toLocaleString(Qt.locale(), "f", 0) : ""
                        online: library.volumeOnline(index)
                        selected: library.selectedVolume === vid
                        onClicked: library.selectVolume(vid)
                        onRightClicked: {
                            driveMenu.volumeId = vid
                            driveMenu.label = name
                            driveMenu.kind = kind
                            driveMenu.online = online
                            driveMenu.popup()
                        }
                        onDoubleClicked: renameDialog.openFor(vid, name)
                    }
                }
            }
        }

        // ---------------------------------------------------------------- grid
        GridView {
            id: grid
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.margins: 8
            clip: true
            model: library.count
            // Columns fill the width exactly, leaving a gutter for the scrollbar.
            readonly property real usable: width - 22
            readonly property int columns: Math.max(1, Math.floor(usable / (sizeSlider.value + 4)))
            cellWidth: Math.floor(usable / columns)
            cellHeight: cellWidth
            cacheBuffer: 2000
            // Tiles are recycled instead of rebuilt while scrolling: smooth even when flicking
            // through 200,000 photos.
            reuseItems: true
            // A hard flick should really travel (Qt's defaults stop after a screen or two), and
            // repeated flicks keep adding speed.
            maximumFlickVelocity: 16000
            flickDeceleration: 1200
            boundsBehavior: Flickable.StopAtBounds
            pixelAligned: true

            // Always there, wide enough for a finger, and never shrunk below a grabbable size
            // however big the library gets.
            ScrollBar.vertical: ScrollBar {
                id: gridBar
                policy: ScrollBar.AlwaysOn
                padding: 4
                minimumSize: Math.min(1, 72 / Math.max(1, gridBar.height))
                contentItem: Rectangle {
                    implicitWidth: 10
                    implicitHeight: 72
                    radius: 5
                    color: gridBar.pressed ? win.accent : gridBar.hovered ? "#9a9a9a" : "#6e6e6e"
                }
                background: Rectangle {
                    implicitWidth: 18
                    color: gridBar.pressed || gridBar.hovered ? "#26ffffff" : "transparent"
                    radius: 9
                }
            }

            // While dragging the scrollbar: which date she's at.
            Rectangle {
                parent: grid
                visible: gridBar.pressed && dateLabel.text !== ""
                anchors.right: parent.right
                anchors.rightMargin: 28
                y: Math.max(0, Math.min(grid.height - height,
                                        gridBar.y + gridBar.contentItem.y + gridBar.contentItem.height / 2 - height / 2))
                width: dateLabel.implicitWidth + 24
                height: 32
                radius: 16
                color: "#303030"
                border.color: "#444444"
                Label {
                    id: dateLabel
                    anchors.centerIn: parent
                    color: win.ink
                    font.pixelSize: 13
                    text: {
                        if (!gridBar.pressed) return ""
                        const i = grid.indexAt(grid.cellWidth / 2, grid.contentY + grid.cellHeight / 2)
                        return i < 0 ? "" : library.caption(i).split(" \u00B7 ")[0]
                    }
                }
            }

            delegate: Item {
                required property int index
                width: grid.cellWidth
                height: grid.cellHeight

                Rectangle {
                    anchors.fill: parent
                    anchors.margins: 2
                    color: "#2a2a2a"
                    clip: true

                    // No thumbnail yet (or the file couldn't be read): show its name instead of a blank tile.
                    Column {
                        readonly property string name: library.placeholder(index)
                        visible: name !== ""
                        anchors.centerIn: parent
                        width: parent.width - 16
                        spacing: 6
                        Label {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: "\u25A1"
                            color: win.quiet
                            font.pixelSize: 28
                        }
                        Label {
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            text: parent.name
                            color: win.quiet
                            font.pixelSize: 11
                            elide: Text.ElideMiddle
                        }
                    }

                    Image {
                        anchors.fill: parent
                        source: library.thumbUrl(index)
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        sourceSize.width: 512
                        sourceSize.height: 512
                        opacity: library.isOffline(index) ? 0.55 : 1.0
                    }

                    // Videos: play mark + length, bottom-left like Google Photos.
                    Rectangle {
                        readonly property string len: library.duration(index)
                        visible: len !== ""
                        anchors.left: parent.left
                        anchors.bottom: parent.bottom
                        anchors.margins: 6
                        width: videoText.implicitWidth + 12
                        height: 20
                        radius: 10
                        color: "#cc000000"
                        Label {
                            id: videoText
                            anchors.centerIn: parent
                            text: "\u25B6 " + parent.len
                            color: win.ink
                            font.pixelSize: 11
                        }
                    }

                    // Drive unplugged: still browsable from the cache.
                    Rectangle {
                        visible: library.isOffline(index)
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 6
                        width: offlineText.implicitWidth + 12
                        height: 20
                        radius: 10
                        color: "#cc000000"
                        Label {
                            id: offlineText
                            anchors.centerIn: parent
                            text: "Drive offline"
                            color: win.ink
                            font.pixelSize: 11
                        }
                    }

                    ToolTip.visible: hover.hovered && !viewer.visible
                    ToolTip.text: library.caption(index)
                    HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: viewer.openAt(index) }
                }
            }

            // Ctrl+wheel resizes thumbnails, like Dolphin.
            WheelHandler {
                acceptedModifiers: Qt.ControlModifier
                onWheel: (event) => {
                    sizeSlider.value = Math.max(sizeSlider.from, Math.min(sizeSlider.to,
                        sizeSlider.value + event.angleDelta.y / 6))
                }
            }
        }
    }
}
