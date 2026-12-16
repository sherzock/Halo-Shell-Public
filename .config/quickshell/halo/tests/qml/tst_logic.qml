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
}
