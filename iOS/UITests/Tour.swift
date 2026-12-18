import XCTest

/// Walks through the app with made-up content, as a person would.
final class Tour: XCTestCase {
    private let app = XCUIApplication()
    override func setUp() {
        continueAfterFailure = false
        // Belt and braces with the simctl grant: if iOS still asks about Photos, allow it.
        addUIInterruptionMonitor(withDescription: "Photos permission") { a in for t in ["Allow Full Access", "Allow", "OK"] where a.buttons[t].exists { a.buttons[t].tap(); return true }; return false }
    }
    /// Starts the app with made-up content, on the given tab (opened by a launch argument, so no tab bar tap is needed).
    private func launch(_ tab: String? = nil) { app.launchArguments = ["--samples"] + (tab.map { ["--tab", $0] } ?? []); app.launch() }
    private func photo(_ n: String) { let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = n; a.lifetime = .keepAlways; add(a) }
    /// Waits for an element; if it never comes, says what was on screen instead, so a failed CI run shows why.
    private func wait(_ e: XCUIElement, _ what: String, _ t: Double = 30, file: StaticString = #filePath, line: UInt = #line) {
        if e.waitForExistence(timeout: t) { return }
        let tree = app.debugDescription; let a = XCTAttachment(string: tree); a.name = "screen when \(what) was missing"; a.lifetime = .keepAlways; add(a); photo("missing \(what)")
        XCTFail("\(what) did not appear in \(Int(t))s. On screen: \(app.staticTexts.allElementsBoundByIndex.prefix(25).map(\.label)) buttons: \(app.buttons.allElementsBoundByIndex.prefix(25).map(\.label))", file: file, line: line)
    }
    /// Opens a tab by its tab bar button if the app isn't already on it.
    private func tab(_ n: String, until e: XCUIElement) {
        if e.waitForExistence(timeout: 15) { return }
        for b in [app.tabBars.buttons[n], app.buttons[n].firstMatch, app.otherElements[n].firstMatch] where b.exists { b.tap(); if e.waitForExistence(timeout: 10) { return } }
    }

    func testRecordings() {
        launch(); wait(app.buttons["record"], "the Record button"); photo("1 record")
        let r = app.staticTexts["Recording sample"]; wait(r, "the sample recording"); let l = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'B' AND label CONTAINS ':0'")).firstMatch; XCTAssertTrue(l.exists && (l.label.contains("0:06") || l.label.contains("0:05")), "with its length: \(l.exists ? l.label : "none") \(app.staticTexts.allElementsBoundByIndex.map(\.label))"); r.tap()
        wait(app.buttons["photos"], "Save to Photos"); app.buttons["photos"].tap(); app.tap(); wait(app.descendants(matching: .any)["note"], "the Saved to Photos note", 20); photo("2a saved")
        app.staticTexts["Recording sample"].tap()
        let from = app.descendants(matching: .any)["from"].firstMatch; wait(from, "the player's trim bar"); sleep(1); photo("2 player")
        from.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.5)).press(forDuration: 0.2, thenDragTo: app.coordinate(withNormalizedOffset: .init(dx: 0.55, dy: 0)).withOffset(.init(dx: 0, dy: from.frame.midY)))
        let save = app.buttons["share"]; XCTAssertEqual(save.label, "Save trimmed copy"); save.tap(); XCTAssertTrue(app.staticTexts["Recording sample trimmed"].waitForExistence(timeout: 10), "the trimmed copy is listed"); photo("3 trimmed")
    }
    func testMarkup() {
        launch("snap"); tab("Snap", until: app.buttons["Sample"]); wait(app.buttons["Sample"], "the Snap tab's Sample button"); photo("4 snap"); app.buttons["Sample"].tap()
        let p = app.descendants(matching: .any)["picture"].firstMatch; wait(p, "the markup picture"); func at(_ x: Double, _ y: Double) -> XCUICoordinate { p.coordinate(withNormalizedOffset: .init(dx: x, dy: y)) }
        XCTAssertFalse(app.buttons["Undo"].isEnabled); at(0.35, 0.6).press(forDuration: 0.1, thenDragTo: at(0.5, 0.85)); XCTAssertTrue(app.buttons["Undo"].isEnabled, "an arrow was drawn")
        app.buttons["Blur"].tap(); at(0.55, 0.2).press(forDuration: 0.1, thenDragTo: at(0.7, 0.35)); app.buttons["Number"].tap(); at(0.35, 0.15).tap()
        app.buttons["Text"].tap(); at(0.35, 0.55).tap(); let f = app.alerts.textFields.firstMatch; XCTAssertTrue(f.waitForExistence(timeout: 5)); f.typeText("Tap last"); app.alerts.buttons["Add"].tap(); sleep(1); photo("5 markup")
        app.buttons["Share"].tap(); XCTAssertTrue(app.otherElements["ActivityListView"].waitForExistence(timeout: 12) || app.navigationBars["UIActivityContentView"].exists, "the share sheet opens"); photo("6 share")
    }
    func testGuide() {
        launch("guide"); let s = app.descendants(matching: .any)["step2"].firstMatch, s1 = app.descendants(matching: .any)["step1"].firstMatch; tab("Guide", until: s1); wait(s1, "the sample guide's step 1"); photo("7 guide")
        let pic = app.images["Picture, no spot marked"].firstMatch; wait(pic, "the guide picture"); pic.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.6)).tap(); XCTAssertTrue(app.images["Picture, spot marked"].firstMatch.waitForExistence(timeout: 5), "tapping marks the spot")
        for _ in 0..<4 where !s.isHittable { app.swipeUp() }; s.tap(); s.typeText("Tap Save"); photo("8 guide step"); app.swipeDown(); sleep(1); app.navigationBars.buttons["Save"].firstMatch.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.5)).tap(); let pdf = app.buttons["PDF"]; XCTAssertTrue(pdf.waitForExistence(timeout: 5), "the Save menu opens"); pdf.tap()
        XCTAssertTrue(app.otherElements["ActivityListView"].waitForExistence(timeout: 15) || app.navigationBars["UIActivityContentView"].exists, "the PDF can be shared"); photo("9 share guide")
    }
}
