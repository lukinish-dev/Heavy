import XCTest

// The simulator workflow installs a January 31 journal with an active timer and 15 cards.
final class WorkoutSwipeUITests: XCTestCase {
    @MainActor
    func testSwipesScrollingAndEditing() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        let jan31 = app.buttons["workout.date.2026-01-31"]
        let feb1 = app.buttons["workout.date.2026-02-01"]
        let feb2 = app.buttons["workout.date.2026-02-02"]
        let timer = app.buttons["Приостановить тренировку"]
        XCTAssertTrue(jan31.waitForExistence(timeout: 20), String(app.debugDescription.prefix(3200)))
        XCTAssertTrue(timer.exists)

        func drag(_ start: CGVector, _ end: CGVector) {
            app.coordinate(withNormalizedOffset: start)
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: end))
        }

        app.buttons["Следующий день"].tap()
        XCTAssertTrue(feb1.waitForExistence(timeout: 4))
        XCTAssertFalse(timer.exists)
        let left = CGVector(dx: 0.18, dy: 0.55)
        let right = CGVector(dx: 0.82, dy: 0.55)
        drag(right, left)
        XCTAssertTrue(feb2.waitForExistence(timeout: 4))
        drag(left, right)
        XCTAssertTrue(feb1.waitForExistence(timeout: 4))
        drag(left, right)
        XCTAssertTrue(jan31.waitForExistence(timeout: 4))
        XCTAssertTrue(timer.exists)

        let weight = app.textFields["Вес, подход 1"].firstMatch
        XCTAssertTrue(weight.waitForExistence(timeout: 5))
        weight.tap()
        weight.typeText("85")
        drag(CGVector(dx: 0.78, dy: 0.32), CGVector(dx: 0.22, dy: 0.32))
        XCTAssertTrue(jan31.exists)
        app.terminate()
        app.launch()
        XCTAssertTrue(jan31.waitForExistence(timeout: 10))
        XCTAssertEqual(weight.value as? String, "85")
        XCTAssertTrue(timer.exists)

        let first = app.textFields.matching(NSPredicate(format: "value == %@", "Тяга 1")).firstMatch
        XCTAssertTrue(first.isHittable)
        drag(CGVector(dx: 0.54, dy: 0.8), CGVector(dx: 0.39, dy: 0.24))
        XCTAssertTrue(jan31.exists)
        XCTAssertFalse(first.isHittable)
        app.swipeUp()
        XCTAssertTrue(jan31.exists)
        app.buttons["Предыдущий день"].tap()
        XCTAssertTrue(app.buttons["workout.date.2026-01-30"].waitForExistence(timeout: 4))
        drag(right, left)
        XCTAssertTrue(jan31.waitForExistence(timeout: 4))
        XCTAssertTrue(timer.exists)
    }
}
