import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// Full-screen photo/video viewer, over the whole window.
//
// * Photos sit side by side in a horizontal paging list, so a swipe or a flick slides the
//   next one in under her finger, with momentum, the way phone galleries feel.
// * Each page shows the grid thumbnail at once, then the sharp 2560 px preview (local cache,
//   the Home Library's shared cache, or made from the original on a worker thread), then,
//   when she zooms past what the preview holds, the original file.
// * Zoom: pinch, wheel, + / -, double-click or double-tap. Zoomed in, a drag pans (with
//   momentum) instead of swiping. I = info panel, F = full screen, Esc = back to the grid.
FocusScope {
    id: viewer

    required property var library
    signal closed(int index)

    readonly property int index: list.currentIndex
    readonly property var page: list.currentItem
    property var info: ({})
    property bool infoOpen: false
    property bool chrome: true
    property int restoreVisibility: Window.Windowed

    readonly property color ink: "#e3e3e3"
    readonly property color quiet: "#a8a8a8"
    readonly property color accent: "#a8c7fa"

    visible: false

    // ------------------------------------------------------------------ opening and moving

    function openAt(i) {
        list.model = library.count
        jumpTo(i)              // before showing, so no other page (or its video) starts first
        visible = true
        info = JSON.parse(library.infoJson(index))
        forceActiveFocus()
    }

    function close() {
        const w = Window.window
        if (w && w.visibility === Window.FullScreen)
            exitFullScreen()
        const i = index
        visible = false
        list.model = 0          // drops the pages (and stops any video)
        closed(i)
    }

    // Straight to a photo, no sliding past everything in between.
    function jumpTo(i) {
        if (i < 0 || i >= list.count)
            return
        list.positionViewAtIndex(i, ListView.Beginning)
        list.currentIndex = i
    }
    function next() { if (index + 1 < list.count) list.incrementCurrentIndex() }
    function prev() { if (index > 0) list.decrementCurrentIndex() }

    function toggleFullScreen() {
        const w = Window.window
        if (w.visibility === Window.FullScreen) {
            exitFullScreen()
        } else {
            restoreVisibility = w.visibility
            w.showFullScreen()
        }
    }
    function exitFullScreen() {
        const w = Window.window
        if (restoreVisibility === Window.Maximized) w.showMaximized()
        else w.showNormal()
    }

    Connections {
        target: viewer.library
        // A scan added photos: positions shift, keep showing the same one.
        function onRevisionChanged() {
            if (!viewer.visible || !viewer.page)
                return
            const id = viewer.page.photoId
            list.model = viewer.library.count
            viewer.jumpTo(Math.max(0, viewer.library.indexOf(id)))
        }
    }

    Rectangle { anchors.fill: parent; color: "black" }

    // ------------------------------------------------------------------ the photos
    Item {
        id: area
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.right: viewer.infoOpen ? panel.left : parent.right

        ListView {
            id: list
            anchors.fill: parent
            orientation: ListView.Horizontal
            clip: true
            model: 0
            snapMode: ListView.SnapOneItem
            highlightRangeMode: ListView.StrictlyEnforceRange
            preferredHighlightBegin: 0
            preferredHighlightEnd: width
            highlightMoveDuration: 220
            boundsBehavior: Flickable.StopAtBounds
            flickDeceleration: 4000
            maximumFlickVelocity: 6000
            cacheBuffer: Math.max(1, width)     // the neighbours are ready before she gets there
            // Zoomed in (or mid-pinch), drags belong to the photo, not to paging.
            interactive: !(currentItem && (currentItem.zoomed || currentItem.pinching))

            onCurrentIndexChanged: {
                if (currentIndex >= 0 && viewer.visible)
                    viewer.info = JSON.parse(viewer.library.infoJson(currentIndex))
            }
            // Window resized, full screen, info panel: stay on the same photo.
            onWidthChanged: if (currentIndex >= 0) positionViewAtIndex(currentIndex, ListView.Beginning)

            delegate: Item {
                id: page
                required property int index
                width: list.width
                height: list.height

                readonly property int photoId: viewer.library.photoId(index)
                readonly property bool video: viewer.library.isVideo(index)
                readonly property bool current: ListView.isCurrentItem
                readonly property string thumbSource: viewer.library.thumbUrl(index)
                readonly property string videoSource: video ? viewer.library.videoUrl(index) : ""
                property string previewSource: ""
                property string originalSource: ""
                property string error: ""

                property real zoom: 1
                readonly property bool zoomed: zoom > 1.01
                readonly property bool pinching: pinch.active
                readonly property real maxZoom: 8

                readonly property real aspect: preview.status === Image.Ready ? preview.implicitWidth / preview.implicitHeight
                                             : thumb.status === Image.Ready ? thumb.implicitWidth / thumb.implicitHeight
                                             : 1.5
                readonly property real fitW: Math.min(width, height * aspect)
                readonly property real fitH: fitW / aspect

                Component.onCompleted: previewSource = viewer.library.previewUrl(index)
                onCurrentChanged: if (!current) resetZoom()

                Connections {
                    target: viewer.library
                    function onPreviewReady(id, url, err) {
                        if (id !== page.photoId)
                            return
                        if (url !== "") page.previewSource = url
                        else page.error = err
                    }
                }

                function resetZoom() {
                    zoom = 1
                    flick.contentX = 0
                    flick.contentY = 0
                }
                // Zoom to z keeping the point p (in this page's coordinates) still under the
                // finger / pointer.
                function zoomAt(p, z) {
                    z = Math.max(1, Math.min(maxZoom, z))
                    const u = (flick.contentX + p.x - photo.x) / photo.width
                    const v = (flick.contentY + p.y - photo.y) / photo.height
                    zoom = z
                    flick.contentX = Math.max(0, Math.min(flick.contentWidth - flick.width,
                                                          photo.x + u * photo.width - p.x))
                    flick.contentY = Math.max(0, Math.min(flick.contentHeight - flick.height,
                                                          photo.y + v * photo.height - p.y))
                    // Past the preview's own pixels: bring in the original, if it can be shown.
                    if (fitW * z > preview.implicitWidth * 1.1 && originalSource === "" && !video)
                        originalSource = viewer.library.originalUrl(index)
                }
                function zoomAtScene(sx, sy, z) { zoomAt(mapFromItem(null, sx, sy), z) }
                // Which point of the photo (0..1, 0..1) is under this scene position (tests).
                function photoPointAt(sx, sy) {
                    const p = mapFromItem(null, sx, sy)
                    return Qt.point((flick.contentX + p.x - photo.x) / photo.width,
                                    (flick.contentY + p.y - photo.y) / photo.height)
                }
                // Double-click / double-tap: fit <-> roughly 1:1 with the original.
                function toggleZoom(sx, sy) {
                    if (zoomed) {
                        resetZoom()
                    } else {
                        const full = ((current ? viewer.info.width : 0) || preview.implicitWidth || 2560) / fitW
                        zoomAtScene(sx, sy, Math.max(2, Math.min(maxZoom, full)))
                    }
                }
                function panBy(dx, dy) {
                    flick.contentX = Math.max(0, Math.min(flick.contentWidth - flick.width, flick.contentX - dx))
                    flick.contentY = Math.max(0, Math.min(flick.contentHeight - flick.height, flick.contentY - dy))
                }

                Flickable {
                    id: flick
                    anchors.fill: parent
                    contentWidth: Math.max(width, page.fitW * page.zoom)
                    contentHeight: Math.max(height, page.fitH * page.zoom)
                    interactive: page.zoomed && !page.pinching
                    boundsBehavior: Flickable.StopAtBounds
                    maximumFlickVelocity: 8000
                    clip: true

                    Item {
                        id: photo
                        width: page.fitW * page.zoom
                        height: page.fitH * page.zoom
                        x: (flick.contentWidth - width) / 2
                        y: (flick.contentHeight - height) / 2

                        Image {
                            id: thumb
                            anchors.fill: parent
                            source: page.thumbSource
                            smooth: true
                            visible: preview.status !== Image.Ready
                        }
                        Image {
                            id: preview
                            anchors.fill: parent
                            source: page.previewSource
                            asynchronous: true
                            smooth: true
                            mipmap: true
                        }
                        Image {
                            id: original
                            anchors.fill: parent
                            source: page.originalSource
                            asynchronous: true
                            autoTransform: true   // the original carries her camera's rotation flag
                            smooth: true
                            mipmap: true
                            visible: status === Image.Ready
                        }
                    }

                    // Handlers declared here sit on the content, so they see touches before
                    // the Flickable (and the paging list) do. Positions are taken in scene
                    // coordinates and mapped, so nothing depends on how far it's scrolled.
                    PinchHandler {
                        id: pinch
                        enabled: !page.video
                        target: null
                        grabPermissions: PointerHandler.CanTakeOverFromAnything
                        property real startZoom: 1
                        property point last
                        onActiveChanged: {
                            if (active) {
                                startZoom = page.zoom
                                last = centroid.scenePosition
                            } else if (page.zoom < 1.05) {
                                page.resetZoom()
                            }
                        }
                        onActiveScaleChanged: {
                            if (active)
                                page.zoomAtScene(centroid.scenePosition.x, centroid.scenePosition.y,
                                                 startZoom * activeScale)
                        }
                        onCentroidChanged: {
                            if (!active)
                                return
                            const p = centroid.scenePosition
                            page.panBy(p.x - last.x, p.y - last.y)
                            last = p
                        }
                    }

                    WheelHandler {
                        enabled: !page.video
                        acceptedDevices: PointerDevice.Mouse
                        target: null
                        onWheel: (event) => {
                            const p = point.scenePosition
                            page.zoomAtScene(p.x, p.y, page.zoom * Math.pow(2, event.angleDelta.y / 480))
                        }
                    }

                    TapHandler {
                        enabled: !page.video
                        onDoubleTapped: (eventPoint) => page.toggleZoom(eventPoint.scenePosition.x,
                                                                         eventPoint.scenePosition.y)
                    }
                    // On the touchscreen a single tap hides / shows the buttons, like the Photos app.
                    TapHandler {
                        acceptedDevices: PointerDevice.TouchScreen
                        onSingleTapped: viewer.chrome = !viewer.chrome
                    }
                }

                // Videos play over their poster frame, on the current page only.
                Loader {
                    id: videoLoader
                    anchors.fill: parent
                    active: page.current && viewer.visible && page.video && page.videoSource !== ""
                    source: "VideoPane.qml"
                    onLoaded: item.source = Qt.binding(() => page.videoSource)
                }
                property alias videoPane: videoLoader.item

                BusyIndicator {
                    anchors.centerIn: parent
                    running: page.current && page.previewSource === "" && page.error === "" && !page.video
                    visible: running
                }
                BusyIndicator {
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.margins: 16
                    width: 32
                    height: 32
                    running: original.status === Image.Loading
                    visible: running
                }

                // Messages: preview couldn't be made, drive unplugged, no video support...
                Rectangle {
                    readonly property string text: page.error !== "" && thumb.status !== Image.Ready
                            ? "Can't show this photo: " + page.error
                        : page.video && page.videoSource === ""
                            ? "This video's drive isn't plugged in. Plug it in to play it."
                        : page.video && videoLoader.status === Loader.Error
                            ? "Video playback needs Qt Multimedia, which isn't installed."
                        : page.error !== "" && page.previewSource === ""
                            ? "Showing a small preview: " + page.error + "."
                        : ""
                    visible: text !== ""
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 24
                    width: msg.implicitWidth + 32
                    height: 36
                    radius: 18
                    color: "#cc202020"
                    Label {
                        id: msg
                        anchors.centerIn: parent
                        text: parent.text
                        color: viewer.ink
                        font.pixelSize: 13
                    }
                }
            }
        }

        // ---- previous / next arrows
        RoundButton {
            visible: viewer.chrome && viewer.index > 0
            anchors.left: parent.left
            anchors.leftMargin: 16
            anchors.verticalCenter: parent.verticalCenter
            width: 52; height: 52
            text: "‹"
            font.pixelSize: 30
            focusPolicy: Qt.NoFocus
            opacity: hovered ? 1 : 0.7
            onClicked: viewer.prev()
        }
        RoundButton {
            visible: viewer.chrome && viewer.index + 1 < list.count
            anchors.right: parent.right
            anchors.rightMargin: 16
            anchors.verticalCenter: parent.verticalCenter
            width: 52; height: 52
            text: "›"
            font.pixelSize: 30
            focusPolicy: Qt.NoFocus
            opacity: hovered ? 1 : 0.7
            onClicked: viewer.next()
        }

        // ---- top bar
        Rectangle {
            visible: viewer.chrome
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            height: 72
            gradient: Gradient {
                GradientStop { position: 0; color: "#b0000000" }
                GradientStop { position: 1; color: "#00000000" }
            }
            RowLayout {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 8
                spacing: 6
                ToolButton {
                    text: "←"
                    font.pixelSize: 22
                    focusPolicy: Qt.NoFocus
                    onClicked: viewer.close()
                    ToolTip.visible: hovered
                    ToolTip.text: "Back to photos (Esc)"
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    Label {
                        text: viewer.info.title || ""
                        color: viewer.ink
                        font.pixelSize: 15
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }
                    Label {
                        text: (viewer.info.name ? viewer.info.name + "  ·  " : "")
                              + (viewer.index + 1).toLocaleString(Qt.locale(), "f", 0) + " of "
                              + list.count.toLocaleString(Qt.locale(), "f", 0)
                        color: viewer.quiet
                        font.pixelSize: 12
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }
                }
                ToolButton {
                    visible: viewer.page ? viewer.page.zoomed : false
                    text: viewer.page ? Math.round(viewer.page.zoom * 100) + "%" : ""
                    font.pixelSize: 13
                    focusPolicy: Qt.NoFocus
                    onClicked: viewer.page.resetZoom()
                    ToolTip.visible: hovered
                    ToolTip.text: "Fit to screen (0)"
                }
                ToolButton {
                    text: "ⓘ"
                    font.pixelSize: 20
                    highlighted: viewer.infoOpen
                    focusPolicy: Qt.NoFocus
                    onClicked: viewer.infoOpen = !viewer.infoOpen
                    ToolTip.visible: hovered
                    ToolTip.text: "Info (I)"
                }
                ToolButton {
                    text: viewer.Window.window && viewer.Window.window.visibility === Window.FullScreen ? "↙" : "↗"
                    font.pixelSize: 20
                    focusPolicy: Qt.NoFocus
                    onClicked: viewer.toggleFullScreen()
                    ToolTip.visible: hovered
                    ToolTip.text: "Full screen (F)"
                }
            }
        }
    }

    // ------------------------------------------------------------------ info panel
    Rectangle {
        id: panel
        visible: viewer.infoOpen
        width: Math.min(340, viewer.width * 0.4)
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        color: "#1f1f1f"

        Flickable {
            anchors.fill: parent
            anchors.margins: 20
            contentHeight: infoColumn.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar {}

            ColumnLayout {
                id: infoColumn
                width: parent.width
                spacing: 14

                RowLayout {
                    Layout.fillWidth: true
                    Label {
                        text: "Info"
                        color: viewer.ink
                        font.pixelSize: 20
                        Layout.fillWidth: true
                    }
                    ToolButton {
                        text: "✕"
                        focusPolicy: Qt.NoFocus
                        onClicked: viewer.infoOpen = false
                    }
                }

                Repeater {
                    model: viewer.info.rows || []
                    delegate: ColumnLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: 2
                        Label { text: modelData.label; color: viewer.quiet; font.pixelSize: 12 }
                        Label {
                            text: modelData.value
                            color: viewer.ink
                            font.pixelSize: 14
                            wrapMode: Text.Wrap
                            Layout.fillWidth: true
                        }
                    }
                }

                ColumnLayout {
                    visible: (viewer.info.place || "") !== ""
                    Layout.fillWidth: true
                    spacing: 2
                    Label { text: "Location"; color: viewer.quiet; font.pixelSize: 12 }
                    RowLayout {
                        Layout.fillWidth: true
                        Label {
                            text: viewer.info.place || ""
                            color: viewer.ink
                            font.pixelSize: 14
                            Layout.fillWidth: true
                        }
                        Button {
                            text: "Map"
                            focusPolicy: Qt.NoFocus
                            onClicked: Qt.openUrlExternally(viewer.info.map)
                        }
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    Label { text: "Tags"; color: viewer.quiet; font.pixelSize: 12 }
                    Label {
                        visible: !(viewer.info.tags && viewer.info.tags.length)
                        text: "No tags yet"
                        color: viewer.quiet
                        font.pixelSize: 14
                    }
                    Flow {
                        Layout.fillWidth: true
                        spacing: 6
                        Repeater {
                            model: viewer.info.tags || []
                            delegate: Rectangle {
                                required property string modelData
                                width: tagText.implicitWidth + 20
                                height: 28
                                radius: 14
                                color: "#303030"
                                Label {
                                    id: tagText
                                    anchors.centerIn: parent
                                    text: modelData
                                    color: viewer.ink
                                    font.pixelSize: 12
                                }
                            }
                        }
                    }
                }

                Rectangle { Layout.fillWidth: true; height: 1; color: "#333333" }

                Label {
                    text: viewer.info.backedUp ? "✓ Backed up to the Home Library" : "Not in the Home Library yet"
                    color: viewer.info.backedUp ? viewer.accent : viewer.quiet
                    font.pixelSize: 13
                }

                Label { text: "Files"; color: viewer.quiet; font.pixelSize: 12 }
                Repeater {
                    model: viewer.info.files || []
                    delegate: ColumnLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: 1
                        RowLayout {
                            Layout.fillWidth: true
                            Label {
                                text: (modelData.home ? "⌂ " : "") + modelData.drive
                                color: viewer.ink
                                font.pixelSize: 14
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                            Label {
                                text: modelData.state === "online" ? "plugged in"
                                    : modelData.state === "offline" ? "not plugged in" : "missing"
                                color: modelData.state === "online" ? viewer.accent : viewer.quiet
                                font.pixelSize: 12
                            }
                        }
                        Label {
                            text: modelData.path
                            color: viewer.quiet
                            font.pixelSize: 12
                            wrapMode: Text.WrapAnywhere
                            Layout.fillWidth: true
                        }
                    }
                }
            }
        }
    }


    // ------------------------------------------------------------------ keyboard
    Keys.onPressed: (event) => {
        const p = page
        const mid = p ? p.mapToItem(null, p.width / 2, p.height / 2) : Qt.point(0, 0)
        switch (event.key) {
        case Qt.Key_Right: case Qt.Key_PageDown: next(); break
        case Qt.Key_Left: case Qt.Key_PageUp: prev(); break
        case Qt.Key_Home: jumpTo(0); break
        case Qt.Key_End: jumpTo(list.count - 1); break
        case Qt.Key_Escape: case Qt.Key_Backspace: close(); break
        case Qt.Key_I: infoOpen = !infoOpen; break
        case Qt.Key_F: case Qt.Key_F11: toggleFullScreen(); break
        case Qt.Key_Space:
            if (p && p.videoPane) p.videoPane.toggle()
            else next()
            break
        case Qt.Key_Plus: case Qt.Key_Equal:
            if (p) p.zoomAtScene(mid.x, mid.y, p.zoom * 1.5)
            break
        case Qt.Key_Minus:
            if (p) p.zoomAtScene(mid.x, mid.y, p.zoom / 1.5)
            break
        case Qt.Key_0: if (p) p.resetZoom(); break
        default:
            return
        }
        event.accepted = true
    }
}
