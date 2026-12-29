import XCTest
@testable import RibbonKeysCore

final class CoreTests: XCTestCase {
    let map = try! Keymap(json: Data("""
    {"excel": {"*": {"hi": "1", "wp": "1"}, "HI": {"Insert Sheet Rows": "R"}, "HO": {"AutoFit Column Width": "I"},
               "WF": {"Freeze Panes": "F", "Unfreeze Panes": "F", "Freeze Top Row": "R", "Freeze First Column": "C"},
               "HL": {"Highlight Cells Rules": "H", "Color Scales": "S"},
               "HLH": {"Greater Than...": "G"}}}
    """.utf8))

    func session() -> KeyTipSession {
        var s = KeyTipSession(keymap: map)
        s.app = "excel"
        return s
    }
    func tapOption(_ s: inout KeyTipSession) { s.optionDown(otherModifiers: false); s.optionUp() }

    func testShippedKeymapIsValid() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Resources/keymaps.json")
        let data = try Data(contentsOf: url)
        _ = try Keymap(json: data)
        let raw = try JSONDecoder().decode([String: Keymap.Menus].self, from: data)
        for (app, menus) in raw { for (path, items) in menus { for (title, key) in items {
            XCTAssertEqual(key.count, 1, "\(app) \(path) \(title)")
        } } }
    }

    func testWindowsLettersWin() {
        XCTAssertEqual(map.assignKeys(app: "excel", path: "WF",
            titles: ["Freeze Panes", "Freeze Top Row", "Freeze First Column"]), ["F", "R", "C"])
        XCTAssertEqual(map.assignKeys(app: "excel", path: "WF", titles: ["Unfreeze Panes"]), ["F"])
    }

    func testBritishSpellingAndEllipsis() {
        XCTAssertEqual(map.assignKeys(app: "excel", path: "HL", titles: ["Colour Scales"]), ["S"])
        XCTAssertEqual(map.assignKeys(app: "excel", path: "HLH", titles: ["Greater Than…"]), ["G"])
    }

    func testUnmappedItemsGetUniqueKeys() {
        let keys = map.assignKeys(app: "excel", path: "ZZ", titles: ["Alpha", "Apple", "", "Alpha"])
        XCTAssertNil(keys[2])
        XCTAssertEqual(Set(keys.compactMap { $0 }).count, 3)
    }

    func testHeadingsGetNoKeyButKnownDisabledItemsDo() {
        XCTAssertEqual(map.assignKeys(app: "excel", path: "WF",
            titles: ["Window Options", "Freeze Panes", "Other"], enabled: [false, false, true]), [nil, "F", "O"])
    }

    func testHyphensDoNotMatter() {
        XCTAssertEqual(map.assignKeys(app: "excel", path: "HO", titles: ["Auto-fit Column Width"]), ["I"])
    }

    func testMenuWithoutItemsIsStillKnown() throws {
        let map = try Keymap(json: Data(#"{"excel": {"MI": {}}}"#.utf8))
        XCTAssertTrue(map.isMenu(app: "excel", path: "MI"))
    }

    func testCanonicalPaths() {
        XCTAssertEqual(map.canonical(app: "excel", path: "HZCO"), "HO")
        XCTAssertEqual(map.canonical(app: "excel", path: "HI1"), "HI")
        XCTAssertEqual(map.canonical(app: "excel", path: "HZCI1"), "HI")
        XCTAssertEqual(map.canonical(app: "excel", path: "WZS"), "WZS")
    }

    func testMissingDigitIsSentOnce() {
        var s = session(); tapOption(&s)
        _ = s.key("h", now: 0.1); _ = s.key("i", now: 0.2)
        XCTAssertEqual(s.key("r", now: 0.3), .hold)
        XCTAssertEqual(s.takeDigit(), "1")
        XCTAssertNil(s.takeDigit())
        XCTAssertTrue(s.leadsToMenu)
        XCTAssertEqual(s.menuOpened(path: "HI", keys: ["R"]), "R")
    }

    func testDigitTypedByUserIsNotDoubled() {
        var s = session(); tapOption(&s)
        _ = s.key("h", now: 0.1); _ = s.key("i", now: 0.2)
        XCTAssertEqual(s.key("1", now: 0.3), .pass)
        XCTAssertNil(s.takeDigit())
        XCTAssertEqual(s.key("r", now: 0.4), .hold)
    }

    func testDigitForPlainCommandDoesNotWaitForMenu() {
        var s = session(); tapOption(&s)
        _ = s.key("w", now: 0.1); _ = s.key("p", now: 0.2)
        XCTAssertEqual(s.takeDigit(), "1")
        XCTAssertFalse(s.leadsToMenu)
    }

    func testTypingAfterKeyTipsDisappearIsUntouched() {
        var s = session(); tapOption(&s)
        for (i, c) in "wff".enumerated() {
            XCTAssertEqual(s.key(c, now: 5 + Double(i), tipsShowing: { false }), .pass)
        }
        XCTAssertFalse(s.armed)
    }

    func testOptionTurnsOffOnlyWhenLabelsShow() {
        var s = session()
        s.optionDown(otherModifiers: false); s.optionUp(tipsShowing: false, now: 1)
        _ = s.key("h", now: 1.1)
        s.optionDown(otherModifiers: false); s.optionUp(tipsShowing: true, now: 2)
        XCTAssertFalse(s.armed)
        s.optionDown(otherModifiers: false); s.optionUp(tipsShowing: false, now: 3)
        XCTAssertTrue(s.armed)
    }

    func testFreezePanes() {
        var s = session(); tapOption(&s)
        XCTAssertEqual(s.key("w", now: 1), .pass)
        XCTAssertEqual(s.key("f", now: 1.1), .pass)
        XCTAssertTrue(s.expectsMenu(now: 1.3))
        XCTAssertNil(s.menuOpened(path: "WF", keys: ["F", "R", "C"]))
        XCTAssertEqual(s.key("f", now: 2), .choose("F"))
    }

    func testFastTypingIsHeldForTheMenu() {
        var s = session(); tapOption(&s)
        _ = s.key("w", now: 1); _ = s.key("f", now: 1)
        XCTAssertEqual(s.key("f", now: 1.01), .hold)
        XCTAssertEqual(s.menuOpened(path: "WF", keys: ["F", "R", "C"]), "F")
    }

    func testHeldKeysAreReturnedWhenNoMenuOpens() {
        var s = session(); tapOption(&s)
        _ = s.key("w", now: 1); _ = s.key("f", now: 1); _ = s.key("x", now: 1)
        XCTAssertEqual(s.giveUpWaiting(), ["X"])
        XCTAssertEqual(s.key("f", now: 2), .pass)
        XCTAssertFalse(s.armed)
    }

    func testAltEnterAndAltLetterDoNotArm() {
        var s = session()
        s.optionDown(otherModifiers: false)
        XCTAssertEqual(s.key("\r", now: 1), .pass)
        s.optionUp()
        XCTAssertFalse(s.armed)
        s.optionDown(otherModifiers: true); s.optionUp()
        XCTAssertFalse(s.armed)
    }

    func testPlainTypingIsNeverTouched() {
        var s = session()
        for c in "wff" { XCTAssertEqual(s.key(c, now: 1), .pass) }
        tapOption(&s); tapOption(&s) // on, then off
        for c in "wff" { XCTAssertEqual(s.key(c, now: 1), .pass) }
        XCTAssertFalse(s.isAwaitingMenu)
    }

    func testMouseOpenedMenuIsIgnored() {
        var s = session(); tapOption(&s); s.interrupt()
        XCTAssertFalse(s.expectsMenu(now: 0))
    }

    func testSubmenuTypeAheadAndBack() {
        var s = session(); tapOption(&s)
        _ = s.key("h", now: 1); _ = s.key("l", now: 1)
        _ = s.menuOpened(path: "HL", keys: ["H", "S"])
        XCTAssertEqual(s.key("h", now: 1), .choose("H"))
        s.enteringSubmenu()
        XCTAssertEqual(s.key("g", now: 1), .hold)
        XCTAssertEqual(s.menuOpened(path: "HLH", keys: ["G"]), "G")
        XCTAssertEqual(s.key(nil, isEscape: true, now: 2), .back)
        s.closeMenus(downTo: 1)
        XCTAssertEqual(s.key(nil, isEscape: true, now: 2), .pass)
        s.closeMenus(downTo: 0)
        XCTAssertFalse(s.armed)
    }
}
