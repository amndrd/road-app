import XCTest

final class GestureTests: XCTestCase {
    private func launch() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-route", "seattle"]
        app.launch()
        XCTAssertTrue(app.buttons["Lecture"].waitForExistence(timeout: 15))
        return app
    }

    func testDraggingFreesTheCameraAndRecenterBringsItBack() {
        let app = launch()
        let recenter = app.buttons["Recentrer sur la voiture"]
        XCTAssertFalse(recenter.exists)
        app.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.4))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: .init(dx: 0.3, dy: 0.6)))
        XCTAssertTrue(recenter.waitForExistence(timeout: 3))
        recenter.tap()
        XCTAssertTrue(recenter.waitForNonExistence(timeout: 3))
    }

    func testPinchingKeepsFollowingTheCar() {
        let app = launch()
        app.buttons["Lecture"].tap()
        app.windows.firstMatch.pinch(withScale: 0.5, velocity: -1)
        XCTAssertFalse(app.buttons["Recentrer sur la voiture"].waitForExistence(timeout: 2))
    }

    func testFlatAnd3DAndPlayButtons() {
        let app = launch()
        app.buttons["Passer en 2D"].tap()
        XCTAssertTrue(app.buttons["Passer en 3D"].waitForExistence(timeout: 3))
        app.buttons["Passer en 3D"].tap()
        XCTAssertTrue(app.buttons["Passer en 2D"].waitForExistence(timeout: 3))
        app.buttons["Lecture"].tap()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 3))
    }

    func testChangingPlace() {
        let app = launch()
        app.buttons["Lecture"].tap()
        app.buttons["Changer de lieu"].tap()
        let paris = app.buttons["Paris, Champs-Élysées"]
        XCTAssertTrue(paris.waitForExistence(timeout: 3))
        paris.tap()
        // Le nouveau lieu démarre à l'arrêt.
        XCTAssertTrue(app.buttons["Lecture"].waitForExistence(timeout: 10))
    }

    func testChoosingACarInTheGarage() {
        let app = launch()
        app.buttons["Garage"].tap()
        let choose = app.buttons["Choisir cette voiture"]
        XCTAssertTrue(choose.waitForExistence(timeout: 5))
        app.buttons["Circuit"].tap()
        app.buttons["GT"].tap()
        XCTAssertFalse(choose.isEnabled)
        app.buttons["Quotidien"].tap()
        app.buttons["SUV"].tap()
        XCTAssertTrue(choose.isEnabled)
        choose.tap()
        XCTAssertTrue(app.buttons["Lecture"].waitForExistence(timeout: 5))
    }
}
