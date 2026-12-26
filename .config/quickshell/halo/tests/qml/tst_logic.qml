// tst_logic.qml (2026-12-16): common/Logic.js under qmltestrunner (tests/run.sh).
import QtQuick
import QtTest
import "../../common/Logic.js" as Logic

TestCase {
    name: "Logic"

    function test_mmss() {
        compare(Logic.mmss(0), "00:00")
        compare(Logic.mmss(59.6), "01:00")
        compare(Logic.mmss(600), "10:00")
        compare(Logic.mmss(3599), "59:59")
        compare(Logic.mmss(3600), "1:00:00")
        compare(Logic.mmss(5400 + 7), "1:30:07")
        compare(Logic.mmss(-5), "00:00")
    }

    function test_stepSecs_up() {
        compare(Logic.stepSecs(60, 1), 120)
        compare(Logic.stepSecs(540, 1), 600)        // 9 → 10 min
        compare(Logic.stepSecs(600, 1), 900)        // from 10: steps of 5
        compare(Logic.stepSecs(3300, 1), 3600)      // 55 → 60
        compare(Logic.stepSecs(3600, 1), 4500)      // from 60: steps of 15
        compare(Logic.stepSecs(10800, 1), 10800)    // 3 h is the top
        compare(Logic.stepSecs(13 * 60, 1), 15 * 60)   // an odd length lands on the grid
    }

    function test_stepSecs_down() {
        compare(Logic.stepSecs(60, -1), 60)         // 1 min is the bottom
        compare(Logic.stepSecs(600, -1), 540)       // 10 → 9: back on 1 min steps
        compare(Logic.stepSecs(900, -1), 600)
        compare(Logic.stepSecs(3600, -1), 3300)     // 60 → 55
        compare(Logic.stepSecs(4500, -1), 3600)
    }

    function test_stepSecs_round_trip() {
        for (let s = 60; s < 10800; s = Logic.stepSecs(s, 1))
            compare(Logic.stepSecs(Logic.stepSecs(s, 1), -1), s, "up then down from " + s)
    }

    readonly property var tabs: [{ id: "today" }, { id: "control" }, { id: "system" }, { id: "wifi" }]
    function ids(list) { return list.map(t => t.id).join(" ") }

    function test_tabOrder() {
        compare(ids(Logic.tabOrder(undefined, tabs)), "today control system wifi")
        compare(ids(Logic.tabOrder(["wifi", "today"], tabs)), "wifi today control system")
        compare(ids(Logic.tabOrder(["wifi", "nope", "wifi"], tabs)), "wifi today control system")
        compare(ids(Logic.tabOrder("wifi", tabs)), "today control system wifi")
    }

    function test_sectionIndex() {
        const t = ["Display", "Windows", "Input", "Bar & desktop"]
        compare(Logic.sectionIndex("1", t), 0)
        compare(Logic.sectionIndex("4", t), 3)
        compare(Logic.sectionIndex("40", t), 3)
        compare(Logic.sectionIndex("bar", t), 3)
        compare(Logic.sectionIndex(" WIN", t), 1)
        compare(Logic.sectionIndex("nothing", t), 0)
    }

    function test_mockU() {
            compare(Logic.mockU(1440, 900), 1)          // the mockup itself
            compare(Logic.mockU(2560, 1600), 1600 / 900) // 16:10: by the height, as before
            compare(Logic.mockU(2560, 1080), 1.2)        // 21:9: the height is tighter
            compare(Logic.mockU(1280, 1024), 1280 / 1440) // 5:4: the width is tighter
            compare(Logic.mockU(1080, 1920), 1.2)        // portrait: a 900×1440 frame
            verify(Logic.portrait(1080, 1920)); verify(!Logic.portrait(1280, 1024))
            compare(Logic.mockU(0, 0), 1)
        }
        function test_winU() {
            compare(Logic.winU({ u: 1.5 }, 1), 1.5)
            compare(Logic.winU({ u: 0 }, 1.2), 1.2)
            compare(Logic.winU(null, 1.2), 1.2)
            compare(Logic.winU({}, 2), 2)
        }
        function test_edgeMap() {
        // 1440 laid out → 1920 wide: left half keeps x, right half keeps its distance to the right edge
        compare(Logic.edgeMap(64, 200, 1440, 1920), 64)
        compare(Logic.edgeMap(900, 400, 1440, 1920), 1380)         // 540 from the right before and after
        compare(Logic.edgeMap(900, 400, 1440, 1440), 900)          // same size: untouched
        compare(Logic.edgeMap(800, 100, 1280, 1080), 600)          // lower half, a shorter screen: 480 from the bottom
        compare(Logic.edgeMap(500, 100, 1280, 1080), 500)          // upper half: stays
        compare(Logic.edgeMap(100, 100, 0, 1080), 100)             // no size known: untouched
    }

    // Logic.overflow (2026-12-26, `halo fit`): a 400×300 "window" with things in, beside and past its edges
    Item {
        id: fixture
        x: 0; y: 0; width: 400; height: 300
        Rectangle { x: 10; y: 10; width: 50; height: 50; color: "red" }                  // inside
        Rectangle { objectName: "right"; x: 380; y: 10; width: 50; height: 20; color: "red" }   // 30 past the right
        Rectangle { x: 399; y: 40; width: 2; height: 2; color: "red" }                   // 1 px: within tolerance
        Rectangle { x: -40; y: 100; width: 50; height: 20; color: "transparent" }        // paints nothing
        Rectangle { objectName: "bleed"; x: -40; y: 100; width: 50; height: 20; color: "red" }  // on purpose
        Rectangle { x: -40; y: 130; width: 50; height: 20; color: "red"; visible: false }
        Text { objectName: "long"; x: 300; y: 200; width: 60; text: "a line much longer than sixty pixels"; font.pixelSize: 14 }
        Text { x: 300; y: 230; width: 60; elide: Text.ElideRight; text: "a line much longer than sixty pixels"; font.pixelSize: 14 }
        Item {   // a clip: what it holds can't spill past it
            x: 200; y: 250; width: 100; height: 40; clip: true
            Rectangle { x: 0; y: 0; width: 500; height: 500; color: "red" }
        }
        Rectangle {   // 600 wide, scaled to half: 300 on screen, inside
            x: 50; y: 60; width: 600; height: 20; color: "red"; scale: 0.5; transformOrigin: Item.TopLeft
        }
        Item {   // a clip that itself reaches past the bottom
            objectName: "lowclip"; x: 20; y: 280; width: 50; height: 50; clip: true
            Rectangle { width: 10; height: 10; color: "red" }
        }
    }
    when: windowShown
    visible: true   // the runner keeps a TestCase hidden, and overflow skips what is not visible
    function test_overflow() {
        const o = Logic.overflow(fixture, 400, 300)
        const names = o.map(e => e.what.split(" ").slice(1).join(" "))
        compare(o.length, 3, JSON.stringify(o))
        verify(names.indexOf("right") >= 0)
        verify(names.indexOf("lowclip") >= 0)
        verify(names.indexOf("long") >= 0)   // its painted text, not its 60 px box
        const r = o.find(e => e.what.endsWith("right"))
        compare(r.r, 30); compare(r.l, 0); compare(r.b, 0)
        compare(o.find(e => e.what.endsWith("lowclip")).b, 30)
        compare(Logic.overflow(null, 400, 300).length, 0)
        compare(Logic.overflow(fixture, 400, 300, 2, 1).length, 1)   // at most max
    }
}
