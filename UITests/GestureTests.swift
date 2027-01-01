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

    /// Jusqu'au pays, puis retour à la voiture : en carte libre comme en roulant.
    func testZoomingOutToTheCountryAndBack() {
        let app = launch()
        let recenter = app.buttons["Recentrer sur la voiture"]
        for isDriving in [false, true] {
            if isDriving { app.buttons["Lecture"].tap() }
            for _ in 0..<9 { app.windows.firstMatch.pinch(withScale: 0.15, velocity: -4) }
            Thread.sleep(forTimeInterval: 3)
            keep(app, "loin-\(isDriving)")
            XCTAssertTrue(recenter.waitForExistence(timeout: 3))
            recenter.tap()
            XCTAssertTrue(recenter.waitForNonExistence(timeout: 3))
            Thread.sleep(forTimeInterval: 5)
            keep(app, "retour-\(isDriving)")
        }
    }

    private func keep(_ app: XCUIApplication, _ name: String) {
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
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

    /// Du sombre au clair pendant que la voiture roule : les réglages changent, la conduite continue.
    func testChangingTheAppearanceWhileDriving() {
        let app = launch()
        app.buttons["Lecture"].tap()
        for mode in ["Sombre", "Classique", "Clair", "Signature", "Automatique", "Épuré", "Détaillé", "Normal"] {
            app.buttons["Réglages"].tap()
            let choice = app.buttons[mode]
            XCTAssertTrue(choice.waitForExistence(timeout: 5))
            choice.tap()
            XCTAssertTrue(choice.isSelected)
            app.buttons["Fermer"].tap()
            XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 5))
            Thread.sleep(forTimeInterval: 6)
            keep(app, mode)
        }
        XCTAssertFalse(app.buttons["Recentrer sur la voiture"].exists)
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
        XCTAssertTrue(choose.isEnabled)
        choose.tap()
        XCTAssertTrue(app.buttons["Lecture"].waitForExistence(timeout: 5))
    }
}
