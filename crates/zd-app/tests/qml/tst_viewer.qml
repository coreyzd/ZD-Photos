import QtQuick
import QtTest
import "../../qml"

// Touch tests for the viewer: swipes, flicks and pinches as her touchscreen sends them.
// Run: qmltestrunner -input crates/zd-app/tests/qml   (needs a display, or QT_QPA_PLATFORM=offscreen)
Item {
    id: root
    width: 1000
    height: 700

    // Stand-in for the Rust Library: 20 photos, 3:2, previews ready at once.
    QtObject {
        id: lib
        property int count: 20
        signal previewReady(int id, string url, string error)
        signal revisionChanged()
        readonly property string png: "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAASwAAADICAIAAADdvUsCAAACRUlEQVR4Xu3TMQ0AIADAMEAmmhCGLIKKPa2BXZv73AF0VpcGPhNCzIQQMyHETAgxE0LMhBAzIcRMCDETQsyEEDMhxEwIMRNCzIQQMyHETAgxE0LMhBAzIcRMCDETQsyEEDMhxEwIMRNCzIQQMyHETAgxE0LMhBAzIcRMCDETQsyEEDMhxEwIMRNCzIQQMyHETAgxE0LMhBAzIcRMCDETQsyEEDMhxEwIMRNCzIQQMyHETAgxE0LMhBAzIcRMCDETQsyEEDMhxEwIMRNCzIQQMyHETAgxE0LMhBAzIcRMCDETQsyEEDMhxEwIMRNCzIQQMyHETAgxE0LMhBAzIcRMCDETQsyEEDMhxEwIMRNCzIQQMyHETAgxE0LMhBAzIcRMCDETQsyEEDMhxEwIMRNCzIQQMyHETAgxE0LMhBAzIcRMCDETQsyEEDMhxEwIMRNCzIQQMyHETAgxE0LMhBAzIcRMCDETQsyEEDMhxEwIMRNCzIQQMyHETAgxE0LMhBAzIcRMCDETQsyEEDMhxEwIMRNCzIQQMyHETAgxE0LMhBAzIcRMCDETQsyEEDMhxEwIMRNCzIQQMyHETAgxE0LMhBAzIcRMCDETQsyEEDMhxEwIMRNCzIQQMyHETAgxE0LMhBAzIcRMCDETQsyEEDMhxEwIMRNCzIQQMyHETAgxE0LMhBAzIcRMCDETQsyEEDMhxEwIMRNCzIQQMyHETAgxE0LMhBAzIcRMCDETQsyEEDMhxEwIMRNCzIQQMyHETAgxE0LMhBB7ZrcDPjT3dKMAAAAASUVORK5CYII="
        function photoId(i) { return i + 1 }
        function indexOf(id) { return id - 1 }
        function isVideo(i) { return false }
        function thumbUrl(i) { return png }
        function previewUrl(i) { return png }
        function videoUrl(i) { return "" }
        function originalUrl(i) { return "" }
        function infoJson(i) { return JSON.stringify({ title: "Photo " + i, width: 3000, height: 2000 }) }
    }

    Viewer {
        id: viewer
        anchors.fill: parent
        library: lib
    }

    TestCase {
        name: "Viewer"
        when: windowShown

        function init() {
            viewer.openAt(5)
            wait(400)
            compare(viewer.index, 5)
        }
        function cleanup() {
            if (viewer.page) viewer.page.resetZoom()
            viewer.close()
        }

        // One finger from x0 to x1 in steps, ms apart.
        function swipe(x0, x1, steps, ms) {
            const t = touchEvent(viewer)
            t.press(0, viewer, x0, 350).commit()
            for (let i = 1; i <= steps; i++) {
                wait(ms)
                t.move(0, viewer, x0 + (x1 - x0) * i / steps, 350).commit()
            }
            t.release(0, viewer, x1, 350).commit()
            wait(600)   // let it settle
        }

        function test_slow_drag_past_half_goes_next() {
            swipe(800, 200, 20, 16)
            compare(viewer.index, 6)
        }

        function test_quick_short_flick_goes_next_and_back() {
            swipe(600, 450, 5, 10)
            compare(viewer.index, 6)
            swipe(450, 600, 5, 10)
            compare(viewer.index, 5)
        }

        // A short, quick flick of the finger is enough, like on a phone.
        function test_short_quick_flick_goes_next() {
            swipe(600, 510, 4, 10)
            compare(viewer.index, 6)
        }

        function test_slow_short_nudge_snaps_back() {
            swipe(600, 560, 10, 40)
            compare(viewer.index, 5)
        }

        // "Eventually it just stopped working": swipe many times in a row.
        function test_twelve_swipes_in_a_row() {
            for (let n = 1; n <= 12; n++) {
                swipe(700, 350, 8, 12)
                compare(viewer.index, 5 + n, "swipe " + n)
            }
        }

        function pinch(cx, cy, fromHalf, toHalf, steps, dy) {
            const t = touchEvent(viewer)
            t.press(0, viewer, cx - fromHalf, cy).press(1, viewer, cx + fromHalf, cy).commit()
            for (let i = 1; i <= steps; i++) {
                wait(16)
                const h = fromHalf + (toHalf - fromHalf) * i / steps
                const y = cy + (dy || 0) * i / steps
                t.move(0, viewer, cx - h, y).move(1, viewer, cx + h, y).commit()
            }
            const h = toHalf, y = cy + (dy || 0)
            t.release(0, viewer, cx - h, y).release(1, viewer, cx + h, y).commit()
            wait(300)
        }

        // Zooms where the fingers are, not into the top-left corner.
        function test_pinch_zooms_around_the_fingers() {
            const p = viewer.page
            const before = p.photoPointAt(650, 420)
            pinch(650, 420, 60, 240, 20)
            verify(p.zoom > 3, "zoom " + p.zoom)
            const after = p.photoPointAt(650, 420)
            fuzzyCompare(after.x, before.x, 0.02)
            fuzzyCompare(after.y, before.y, 0.02)
        }

        function test_pinch_in_another_spot_too() {
            const p = viewer.page
            const before = p.photoPointAt(250, 250)
            pinch(250, 250, 50, 150, 15)
            const after = p.photoPointAt(250, 250)
            fuzzyCompare(after.x, before.x, 0.03)
            fuzzyCompare(after.y, before.y, 0.03)
            verify(p.zoomed)
        }

        // Real fingers: one lands and moves a little before the second lands; they lift one at a time.
        function staggeredPinch(cx, cy) {
            const t = touchEvent(viewer)
            t.press(0, viewer, cx - 60, cy).commit(); wait(30)
            for (let i = 1; i <= 4; i++) { t.move(0, viewer, cx - 60 - i * 8, cy + i * 3).commit(); wait(16) }
            t.stationary(0).press(1, viewer, cx + 60, cy).commit(); wait(30)
            for (let i = 1; i <= 20; i++) {
                t.move(0, viewer, cx - 92 - i * 9, cy + 12).move(1, viewer, cx + 60 + i * 9, cy).commit(); wait(16)
            }
            t.release(1, viewer, cx + 240, cy).stationary(0).commit(); wait(30)
            for (let i = 1; i <= 4; i++) { t.move(0, viewer, cx - 272 - i * 5, cy + 12 + i * 4).commit(); wait(16) }
            t.release(0, viewer, cx - 292, cy + 28).commit()
            wait(400)
        }

        function test_staggered_fingers_zoom_in_place() {
            const p = viewer.page
            const before = p.photoPointAt(650, 420)
            staggeredPinch(650, 420)
            compare(viewer.index, 5)
            verify(p.zoom > 2.5, "zoom " + p.zoom)
            const after = p.photoPointAt(650, 420)
            // The fingers drifted a little while landing / lifting; allow for that.
            fuzzyCompare(after.x, before.x, 0.06)
            fuzzyCompare(after.y, before.y, 0.06)
        }

        // Zoomed in, a drag pans instead of changing photo.
        function test_zoomed_drag_pans() {
            const p = viewer.page
            pinch(500, 350, 50, 200, 15)
            verify(p.zoomed)
            const before = p.photoPointAt(500, 350)
            swipe(700, 400, 12, 16)
            compare(viewer.index, 5)
            verify(p.photoPointAt(500, 350).x > before.x + 0.05)
        }

        // Pinch back out: fits again and swiping works again.
        function test_pinch_out_then_swipe() {
            const p = viewer.page
            pinch(500, 350, 50, 200, 15)
            verify(p.zoomed)
            pinch(500, 350, 200, 40, 15)
            verify(!p.zoomed, "zoom " + p.zoom)
            swipe(800, 200, 20, 16)
            compare(viewer.index, 6)
        }

        function test_keys() {
            viewer.forceActiveFocus()
            keyClick(Qt.Key_Right); wait(400); compare(viewer.index, 6)
            keyClick(Qt.Key_End); wait(100); compare(viewer.index, 19)
            keyClick(Qt.Key_Home); wait(100); compare(viewer.index, 0)
        }
    }
}
