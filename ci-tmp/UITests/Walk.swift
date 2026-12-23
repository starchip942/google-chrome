import XCTest
final class Walk: XCTestCase {
    let app = XCUIApplication()
    func shot(_ n: String) { let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = n; a.lifetime = .keepAlways; add(a) }
    func tap(_ label: String) { XCTAssert(app.buttons[label].firstMatch.waitForExistence(timeout: 8), label)
        let all = app.buttons.matching(identifier: label).allElementsBoundByIndex
        print("TAP", label, all.map { "\($0.frame) \($0.isHittable)" })
        (all.first { $0.isHittable } ?? all[0]).tap() }
    func testWalk() {
        continueAfterFailure = true
        app.launch(); sleep(2); shot("01-home")
        tap("Settings"); sleep(1); shot("02-settings")
        XCTAssertEqual(app.buttons["Browser"].value as? String, "Google")
        XCTAssertEqual(app.buttons["Signature Style"].value as? String, "O")
        tap("Browser"); tap("Signature Style"); shot("03-settings-switched")
        XCTAssertEqual(app.buttons["Browser"].value as? String, "TOR")
        XCTAssertEqual(app.buttons["Signature Style"].value as? String, "X")
        tap("Browser"); tap("Signature Style"); tap("Done"); sleep(1)
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "type URL")).firstMatch.tap(); sleep(4); shot("04-trends")
        app.typeText("example.com"); shot("05-typing"); app.typeText("\n"); sleep(5); shot("06-page")
        tap("Address bar"); sleep(2); shot("07-edit-url")
        app.typeKey(.escape, modifierFlags: []); sleep(2); shot("08-escape")
        let cancel = app.buttons["Cancel"].firstMatch
        if cancel.exists {
            XCTFail("Escape did not close the address bar")
            app.typeKey(.escape, modifierFlags: []); sleep(2)
            if cancel.exists { XCTFail("Nor did a second one"); cancel.tap(); sleep(2) }
        }
        app.typeKey(",", modifierFlags: .command); sleep(3)
        app.typeKey(.escape, modifierFlags: []); sleep(3); shot("08b-escape-settings")
        if app.buttons["Done"].firstMatch.exists { XCTFail("Control: Escape did not close Settings"); tap("Done"); sleep(2) }
        tap("New Tab"); usleep(150000); shot("09-newtab-moving"); sleep(2); shot("10-newtab")
        app.typeKey("l", modifierFlags: .command); sleep(2); shot("11-cmd-l")
        app.typeKey(.downArrow, modifierFlags: []); app.typeKey(.downArrow, modifierFlags: []); sleep(1); shot("12-arrows")
        app.typeText("https://en.wikipedia.org/wiki/Otter\n"); sleep(7); shot("13-wiki")
        app.webViews.firstMatch.swipeUp(); sleep(2); shot("14-scrolled")
        app.webViews.firstMatch.swipeDown(); sleep(2); shot("15-scrolled-back")
        tap("Show tabs"); usleep(100000); shot("16-grid-moving"); sleep(2); shot("17-grid")
        app.staticTexts["Example Domain"].firstMatch.tap(); usleep(150000); shot("18-opening"); sleep(2); shot("19-back-on-example")
        app.typeKey("t", modifierFlags: .command); sleep(3); shot("20-cmd-t")
        app.typeKey(.escape, modifierFlags: []); sleep(2)
        if cancel.exists { XCTFail("Escape did not close an empty address bar"); shot("20b-escape-empty") }
        app.typeKey("w", modifierFlags: .command); sleep(2); shot("21-cmd-w")
        XCUIDevice.shared.orientation = .landscapeLeft; sleep(3); shot("22-landscape")
        XCUIDevice.shared.orientation = .portrait; sleep(2)
        app.buttons["Address bar"].firstMatch.tap(); sleep(1); app.typeText("https://nope.invalid\n"); sleep(4); shot("23-error")
        tap("Back"); sleep(3); shot("24-back")
        XCUIDevice.shared.press(.home); sleep(2); shot("25-icon")
    }
}
