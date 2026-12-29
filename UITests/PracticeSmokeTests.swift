import XCTest

final class PracticeSmokeTests: XCTestCase {
    @MainActor
    func testPracticeAcceptsLiteralInput() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        let editor = app.textViews["practice.editor"]
        reveal(editor, in: app)
        editor.tap()
        editor.typeText("hello")
        XCTAssertEqual(editor.value as? String, "hello")

        let device = XCUIDevice.shared
        defer { device.orientation = .portrait }
        device.orientation = .landscapeLeft
        let window = app.windows.firstMatch
        let landscape = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let frame = window.frame
            return frame.width > frame.height
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [landscape], timeout: 5), .completed)
        XCTAssertEqual(editor.value as? String, "hello")

        device.orientation = .portrait
        let portrait = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let frame = window.frame
            return frame.height > frame.width
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [portrait], timeout: 5), .completed)
        XCTAssertEqual(editor.value as? String, "hello")
    }

    @MainActor
    func testComparisonIsReadOnlyAndClearResets() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        let token = app.textFields["comparison.token"]
        let compare = app.buttons["comparison.run"]
        let baseline = app.descendants(matching: .any)["comparison.baseline"].firstMatch
        let research = app.descendants(matching: .any)["comparison.research"].firstMatch
        // Reach the comparison section before looking for its initially disabled button.
        reveal(token, in: app)
        reveal(compare, in: app)
        XCTAssertFalse(compare.isEnabled)
        reveal(token, in: app, upward: false)
        token.tap()
        token.typeText("teh")
        XCTAssertEqual(token.value as? String, "teh")
        token.typeText("\n")
        reveal(compare, in: app)
        XCTAssertTrue(compare.isEnabled)
        compare.tap()
        reveal(baseline, in: app)
        XCTAssertTrue(baseline.label.contains("Would replace: the"))
        let loading = app.descendants(matching: .any)["comparison.loading"].firstMatch
        if loading.exists {
            let finished = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: loading)
            XCTAssertEqual(XCTWaiter.wait(for: [finished], timeout: 45), .completed,
                           "Expanded dictionary verification did not finish")
        }
        XCTAssertFalse(app.descendants(matching: .any)["comparison.unavailable"].firstMatch.exists)
        reveal(research, in: app)
        XCTAssertTrue(research.label.contains("Draft keyboard decision"))
        XCTAssertTrue(research.label.contains("Would replace: the"))
        reveal(token, in: app, upward: false)
        XCTAssertEqual(token.value as? String, "teh")
        let clear = app.buttons["comparison.clear"]
        reveal(clear, in: app)
        clear.tap()
        reveal(compare, in: app, upward: false)
        XCTAssertFalse(compare.isEnabled)
        XCTAssertFalse(baseline.exists)
        XCTAssertFalse(research.exists)
        reveal(token, in: app, upward: false)
        XCTAssertEqual(token.value as? String, token.placeholderValue)

        token.tap()
        token.typeText("colour")
        token.typeText("\n")
        reveal(compare, in: app)
        compare.tap()
        let protection = app.descendants(matching: .any)["comparison.protection"].firstMatch
        reveal(protection, in: app)
        XCTAssertTrue(protection.label.contains("Protected"))
        reveal(research, in: app, upward: false)
        XCTAssertTrue(research.label.contains("Preserve original"))
    }

    @MainActor
    func testHostValidationLiteralValuesAndClear() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        let open = app.descendants(matching: .any)["host.open"].firstMatch
        reveal(open, in: app)
        open.tap()
        XCTAssertTrue(app.navigationBars["Host safety validation"].waitForExistence(timeout: 5))

        let ordinary = app.textFields["host.ordinary"]
        let second = app.textFields["host.second"]
        let numeric = app.textFields["host.numeric"]
        let done = app.buttons["host.dismiss"]

        reveal(ordinary, in: app)
        ordinary.tap()
        ordinary.typeText("hello")
        XCTAssertEqual(ordinary.value as? String, "hello")
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        XCTAssertTrue(done.isHittable)
        done.tap()

        reveal(second, in: app)
        second.tap()
        second.typeText("world")
        XCTAssertEqual(second.value as? String, "world")
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        done.tap()
        XCTAssertEqual(ordinary.value as? String, "hello")

        reveal(numeric, in: app)
        numeric.tap()
        numeric.typeText("12345")
        XCTAssertEqual(numeric.value as? String, "12345")
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        XCTAssertTrue(done.isHittable)
        done.tap()

        let clear = app.buttons["host.clear"]
        reveal(clear, in: app)
        clear.tap()
        for field in [numeric, second, ordinary] {
            reveal(field, in: app, upward: false)
            XCTAssertNotNil(field.placeholderValue)
            XCTAssertEqual(field.value as? String, field.placeholderValue)
        }
    }

    /// Exercise the installed extension, not XCUI's system typing service.
    /// Only modifies the disposable simulator's enabled keyboards.
    @MainActor
    func testZStandaloneKeyboardWithoutAppleEnglish() {
        #if targetEnvironment(simulator)
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        settings.launch()
        for label in ["General", "Keyboard"] {
            let row = settings.staticTexts[label].firstMatch
            reveal(row, in: settings)
            row.tap()
        }
        // The row contains a real button; the container cell has no valid
        // activation point (Build 10 simulator hierarchy). Avoid the title.
        let installed = settings.buttons["KEYBOARDS"].firstMatch
        reveal(installed, in: settings, upward: false)
        installed.tap()
        let add = settings.cells["AddNewKeyboard"].firstMatch
        // Verify the destination by its content, not its ambiguous navigation title.
        XCTAssertTrue(add.waitForExistence(timeout: 10), "Not on installed keyboards list")
        // Build 8 captured the actual picker row: bundle identifier, no space
        // in the app display label, and a position above the visible viewport.
        let bundleID = "com.mlookhere.betterautocorrect"
        let custom = settings.cells.matching(NSPredicate(
            format: "identifier BEGINSWITH %@ OR label CONTAINS[c] %@ OR label CONTAINS[c] %@",
            bundleID, "BetterAutocorrect", "Better Autocorrect")).firstMatch
        if !custom.exists {
            reveal(add, in: settings)
            add.tap()
            let picker = settings.navigationBars["Add New Keyboard"]
            XCTAssertTrue(picker.waitForExistence(timeout: 10))
            let available = settings.cells[bundleID].firstMatch
            reveal(available, in: settings, upward: false)
            available.tap()
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "exists == false"), object: picker)], timeout: 10), .completed,
                           "Keyboard picker did not dismiss")
            XCTAssertTrue(add.waitForExistence(timeout: 10), "Not back on installed keyboards list")
            XCTAssertTrue(custom.waitForExistence(timeout: 10), "Custom keyboard not enabled")
        }
        let english = settings.cells.matching(NSPredicate(format: "label == %@", "English (US)")).firstMatch
        if english.exists {
            english.swipeLeft()
            let delete = settings.buttons["Delete"].firstMatch
            XCTAssertTrue(delete.waitForExistence(timeout: 5), "Could not remove Apple English")
            delete.tap()
            let removed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: english)
            XCTAssertEqual(XCTWaiter.wait(for: [removed], timeout: 10), .completed, "Apple English remains installed")
        }
        XCTAssertFalse(settings.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "English (US)")).firstMatch.exists, "Apple English remains visible")
        XCTAssertTrue(custom.exists, "Custom keyboard must remain installed")

        app.activate()
        let editor = app.textViews["practice.editor"]
        reveal(editor, in: app)
        editor.tap()
        let key = { (label: String) in app.buttons["better.key." + label].firstMatch }
        let letter = key("t")
        if !letter.waitForExistence(timeout: 8) {
            let globe = app.buttons.matching(NSPredicate(format: "label IN %@", ["Next keyboard", "Next Keyboard", "Emoji"])).firstMatch
            XCTAssertTrue(globe.exists, "Cannot switch to the installed extension")
            globe.press(forDuration: 1.2)
            let option = app.descendants(matching: .any).matching(NSPredicate(
                format: "label CONTAINS[c] %@ OR label CONTAINS[c] %@",
                "Better Autocorrect", "BetterAutocorrect")).firstMatch
            XCTAssertTrue(option.waitForExistence(timeout: 5), "Custom keyboard missing from picker")
            option.tap()
        }
        XCTAssertTrue(letter.waitForExistence(timeout: 10), "Better keyboard keys not active")
        let status = key("Next keyboard")
        let privateAccess = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value BEGINSWITH %@", "No Full Access"), object: status)
        XCTAssertEqual(XCTWaiter.wait(for: [privateAccess], timeout: 10), .completed,
                       "Active extension must report no Full Access")
        func tap(_ label: String) {
            let button = key(label)
            XCTAssertTrue(button.waitForExistence(timeout: 5), "Missing Better keyboard key: \(label)")
            button.tap()
        }
        func value(_ expected: String) {
            let matches = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", expected), object: editor)
            XCTAssertEqual(XCTWaiter.wait(for: [matches], timeout: 8), .completed)
        }
        for letter in ["t", "e", "h"] { tap(letter) }
        value("teh")
        XCTAssertTrue(key("Suggestion the").waitForExistence(timeout: 5))
        tap("Space")
        value("the ")
        tap("Undo correction")
        value("teh ")
        for letter in ["h", "e", "l"] { tap(letter) }
        let completion = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "better.key.Suggestion hel")).firstMatch
        XCTAssertTrue(completion.waitForExistence(timeout: 8), "Missing independent completion")
        let completed = String(completion.label.dropFirst("Suggestion ".count))
        completion.tap()
        value("teh " + completed + " ")
        tap("i")
        tap("Space")
        let prediction = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "better.key.Prediction ")).firstMatch
        XCTAssertTrue(prediction.waitForExistence(timeout: 8), "Missing independent prediction")
        let predicted = String(prediction.label.dropFirst("Prediction ".count))
        prediction.tap()
        let prefix = "teh " + completed + " i " + predicted + " "
        value(prefix)
        // Trial auto must actually replace a non-bootstrap typo on Space.
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS %@ AND value CONTAINS %@",
                                                                    "Trial auto", "Bundled"), object: status)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 15), .completed,
                       "Experimental build and verified bundle must be active")
        for letter in ["t", "h", "h", "e"] { tap(letter) }
        value(prefix + "thhe")
        tap("Space")
        value(prefix + "the ")
        tap("Undo correction")
        value(prefix + "thhe ")
        for letter in ["t", "h", "h", "e"] { tap(letter) }
        tap("Space")
        value(prefix + "thhe thhe ")

        // Verify actual extension geometry, both symbol pages and literal editing.
        XCTAssertGreaterThan(key("Space").frame.width, key("t").frame.width * 4)
        XCTAssertGreaterThan(key("Shift").frame.width, key("t").frame.width)
        XCTAssertGreaterThan(key("Delete").frame.width, key("t").frame.width)
        XCTAssertGreaterThan(key("a").frame.minX, key("q").frame.minX)
        tap("Switch letters and symbols")
        XCTAssertTrue(key("1").waitForExistence(timeout: 5))
        XCTAssertTrue(key("@").exists)
        tap("1")
        tap("Switch symbol page")
        XCTAssertTrue(key("[").waitForExistence(timeout: 5))
        XCTAssertTrue(key("€").exists)
        tap("[")
        value(prefix + "thhe thhe 1[")
        tap("Delete")
        tap("Delete")
        tap("Switch letters and symbols")
        XCTAssertTrue(key("q").waitForExistence(timeout: 5))
        value(prefix + "thhe thhe ")
        #else
        XCTFail("This test changes keyboard settings and must run on a simulator")
        #endif
    }

    @MainActor
    private func reveal(_ element: XCUIElement, in app: XCUIApplication, upward: Bool = true,
                        file: StaticString = #filePath, line: UInt = #line) {
        for attempt in 0..<8 {
            if element.exists && element.isHittable { return }
            // Avoid dragging through the nested practice TextEditor or switches.
            // Alternate the form's outer content gutters, above the keyboard.
            let x: CGFloat = attempt.isMultiple(of: 2) ? 0.92 : 0.08
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: upward ? 0.62 : 0.28))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: upward ? 0.28 : 0.62))
            start.press(forDuration: 0.05, thenDragTo: end)
        }
        if !element.exists || !element.isHittable {
            let attachment = XCTAttachment(string: app.debugDescription)
            attachment.name = "Accessibility hierarchy"
            attachment.lifetime = .keepAlways
            add(attachment)
            XCTFail("Missing or inaccessible UI element: \(element)", file: file, line: line)
        }
    }
}
