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
