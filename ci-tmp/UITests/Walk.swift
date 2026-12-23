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
        app.typeText("example.com\n"); sleep(12); shot("01-example")
        app.typeKey("t", modifierFlags: .command); sleep(4)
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
}
