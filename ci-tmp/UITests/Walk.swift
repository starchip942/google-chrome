import XCTest
final class Walk: XCTestCase {
    let app = XCUIApplication()
    func shot(_ n: String) { let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = n; a.lifetime = .keepAlways; add(a) }
    func tap(_ label: String) { XCTAssert(app.buttons[label].firstMatch.waitForExistence(timeout: 8), label)
        let all = app.buttons.matching(identifier: label).allElementsBoundByIndex
        print("TAP", label, all.map { "\($0.frame) \($0.isHittable)" })
        (all.first { $0.isHittable } ?? all[0]).tap() }
    func testSwitching() {
        continueAfterFailure = true
        app.launch(); sleep(2)
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "type URL")).firstMatch.tap(); sleep(3)
        app.typeText("example.com\n")
        XCTAssert(app.webViews.staticTexts.firstMatch.waitForExistence(timeout: 60)); sleep(3); shot("01-example")
        for attempt in 1...3 {
            app.typeKey("t", modifierFlags: .command)
            if app.buttons["Cancel"].firstMatch.waitForExistence(timeout: 12) { break }
            XCTFail("Command-T did nothing, attempt \(attempt)"); shot("01x-no-new-tab-\(attempt)")
        }
        app.typeText("https://en.wikipedia.org/wiki/Otter\n"); sleep(12); shot("02-wiki")
        for round in 1...2 {
            tap("Show tabs"); sleep(3)
            app.staticTexts["Example Domain"].firstMatch.tap(); sleep(2); shot("1\(round)a-grid-example-2s"); sleep(8); shot("1\(round)b-grid-example-10s")
            tap("Show tabs"); sleep(3)
            app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Otter")).firstMatch.tap(); sleep(2); shot("1\(round)c-grid-wiki-2s"); sleep(8); shot("1\(round)d-grid-wiki-10s")
        }
        app.typeKey("1", modifierFlags: .command); sleep(2); shot("20-cmd1-example-2s"); sleep(8); shot("21-cmd1-example-10s")
        app.typeKey("2", modifierFlags: .command); sleep(2); shot("22-cmd2-wiki-2s"); sleep(8); shot("23-cmd2-wiki-10s")
    }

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
        let cancel = app.buttons["Cancel"].firstMatch; cancel.tap(); sleep(2)
        tap("New Tab"); usleep(150000); shot("09-newtab-moving"); sleep(2); shot("10-newtab")
        for attempt in 1...3 {
            app.typeKey("l", modifierFlags: .command)
            if cancel.waitForExistence(timeout: 12) { break }
            XCTFail("Command-L did nothing, attempt \(attempt)")
        }
        sleep(2); shot("11-cmd-l")
        app.typeKey(.downArrow, modifierFlags: []); app.typeKey(.downArrow, modifierFlags: []); sleep(1); shot("12-arrows")
        app.typeText("https://en.wikipedia.org/wiki/Otter\n"); sleep(7); shot("13-wiki")
        app.webViews.firstMatch.swipeUp(); sleep(2); shot("14-scrolled")
        app.webViews.firstMatch.swipeDown(); sleep(2); shot("15-scrolled-back")
        tap("Show tabs"); usleep(100000); shot("16-grid-moving"); sleep(2); shot("17-grid")
        app.staticTexts["Example Domain"].firstMatch.tap(); usleep(150000); shot("18-opening"); sleep(2); shot("19-back-on-example")
        app.typeKey("t", modifierFlags: .command); sleep(3); shot("20-cmd-t")
        cancel.tap(); sleep(2)
        app.typeKey("w", modifierFlags: .command); sleep(2); shot("21-cmd-w")
        XCUIDevice.shared.orientation = .landscapeLeft; sleep(3); shot("22-landscape")
        XCUIDevice.shared.orientation = .portrait; sleep(2)
        app.buttons["Address bar"].firstMatch.tap(); sleep(1); app.typeText("https://nope.invalid\n"); sleep(4); shot("23-error")
        tap("Back"); sleep(3); shot("24-back")
        XCUIDevice.shared.press(.home); sleep(2); shot("25-icon")
    }
}
