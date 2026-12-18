import XCTest

/// Walks through the app with made-up content, as a person would.
final class Tour: XCTestCase {
    private let app = XCUIApplication()
    override func setUp() { continueAfterFailure = false
        addUIInterruptionMonitor(withDescription: "Photos permission") { a in for t in ["Allow Full Access", "Allow", "OK"] where a.buttons[t].exists { a.buttons[t].tap(); return true }; return false }
        app.launchArguments = ["--samples"]; app.launch() }
    private func photo(_ n: String) { let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = n; a.lifetime = .keepAlways; add(a) }
    private func tab(_ n: String) { let b = app.tabBars.buttons[n]; (b.exists ? b : app.buttons[n].firstMatch).tap() }

    func testRecordings() {
        XCTAssertTrue(app.buttons["record"].waitForExistence(timeout: 20)); photo("1 record")
        let r = app.staticTexts["Recording sample"]; XCTAssertTrue(r.waitForExistence(timeout: 15), "the sample recording is listed"); let l = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'B' AND label CONTAINS ':0'")).firstMatch; XCTAssertTrue(l.exists && (l.label.contains("0:06") || l.label.contains("0:05")), "with its length: \(l.exists ? l.label : "none") \(app.staticTexts.allElementsBoundByIndex.map(\.label))"); r.tap()
        XCTAssertTrue(app.buttons["photos"].waitForExistence(timeout: 8), "Save to Photos is offered"); app.buttons["photos"].tap(); XCTAssertTrue(app.descendants(matching: .any)["note"].waitForExistence(timeout: 10), "it says it was saved to Photos"); photo("2a saved")
        app.staticTexts["Recording sample"].tap()
        let from = app.descendants(matching: .any)["from"].firstMatch; XCTAssertTrue(from.waitForExistence(timeout: 8)); sleep(1); photo("2 player")
        from.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.5)).press(forDuration: 0.2, thenDragTo: app.coordinate(withNormalizedOffset: .init(dx: 0.55, dy: 0)).withOffset(.init(dx: 0, dy: from.frame.midY)))
        let save = app.buttons["share"]; XCTAssertEqual(save.label, "Save trimmed copy"); save.tap(); XCTAssertTrue(app.staticTexts["Recording sample trimmed"].waitForExistence(timeout: 10), "the trimmed copy is listed"); photo("3 trimmed")
    }
    func testMarkup() {
        tab("Snap"); XCTAssertTrue(app.buttons["Sample"].waitForExistence(timeout: 10)); photo("4 snap"); app.buttons["Sample"].tap()
        let p = app.descendants(matching: .any)["picture"].firstMatch; XCTAssertTrue(p.waitForExistence(timeout: 8)); func at(_ x: Double, _ y: Double) -> XCUICoordinate { p.coordinate(withNormalizedOffset: .init(dx: x, dy: y)) }
        XCTAssertFalse(app.buttons["Undo"].isEnabled); at(0.35, 0.6).press(forDuration: 0.1, thenDragTo: at(0.5, 0.85)); XCTAssertTrue(app.buttons["Undo"].isEnabled, "an arrow was drawn")
        app.buttons["Blur"].tap(); at(0.55, 0.2).press(forDuration: 0.1, thenDragTo: at(0.7, 0.35)); app.buttons["Number"].tap(); at(0.35, 0.15).tap()
        app.buttons["Text"].tap(); at(0.35, 0.55).tap(); let f = app.alerts.textFields.firstMatch; XCTAssertTrue(f.waitForExistence(timeout: 5)); f.typeText("Tap last"); app.alerts.buttons["Add"].tap(); sleep(1); photo("5 markup")
        app.buttons["Share"].tap(); XCTAssertTrue(app.otherElements["ActivityListView"].waitForExistence(timeout: 12) || app.navigationBars["UIActivityContentView"].exists, "the share sheet opens"); photo("6 share")
    }
    func testGuide() {
        tab("Guide"); let s = app.descendants(matching: .any)["step2"].firstMatch; XCTAssertTrue(app.descendants(matching: .any)["step1"].firstMatch.waitForExistence(timeout: 10)); photo("7 guide")
        let pic = app.images["Picture, no spot marked"].firstMatch; XCTAssertTrue(pic.waitForExistence(timeout: 5)); pic.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.6)).tap(); XCTAssertTrue(app.images["Picture, spot marked"].firstMatch.waitForExistence(timeout: 5), "tapping marks the spot")
        for _ in 0..<4 where !s.isHittable { app.swipeUp() }; s.tap(); s.typeText("Tap Save"); photo("8 guide step"); app.swipeDown(); sleep(1); app.navigationBars.buttons["Save"].firstMatch.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.5)).tap(); let pdf = app.buttons["PDF"]; XCTAssertTrue(pdf.waitForExistence(timeout: 5), "the Save menu opens"); pdf.tap()
        XCTAssertTrue(app.otherElements["ActivityListView"].waitForExistence(timeout: 15) || app.navigationBars["UIActivityContentView"].exists, "the PDF can be shared"); photo("9 share guide")
    }
}
