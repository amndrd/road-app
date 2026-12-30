import CoreLocation
import XCTest

final class LocationTests: XCTestCase {
    /// Lance l'app sur « Ma position » et répond à la question de l'iPhone.
    private func launch(allowing isAllowed: Bool) -> XCUIApplication {
        continueAfterFailure = false
        XCUIDevice.shared.location = XCUILocation(location: CLLocation(latitude: 50.8425, longitude: 4.3625))
        let app = XCUIApplication()
        app.resetAuthorizationStatus(for: .location)
        app.launchArguments = ["-route", "live"]
        app.launch()
        let question = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        XCTAssertTrue(question.waitForExistence(timeout: 10))
        // Une fois, pendant l'utilisation, refuser : toujours dans cet ordre, quelle que soit la langue.
        question.buttons.element(boundBy: isAllowed ? 1 : 2).tap()
        return app
    }

    func testAllowingThePositionOpensTheMap() {
        let app = launch(allowing: true)
        XCTAssertTrue(app.buttons["Passer en 2D"].waitForExistence(timeout: 20))
        XCTAssertFalse(app.buttons["Lecture"].exists, "Pas de bouton lecture avec une vraie position")
        app.buttons["Changer de lieu"].tap()
        app.buttons["Paris, Champs-Élysées"].tap()
        XCTAssertTrue(app.buttons["Lecture"].waitForExistence(timeout: 10))
        app.buttons["Changer de lieu"].tap()
        app.buttons["Ma position"].tap()
        XCTAssertTrue(app.buttons["Lecture"].waitForNonExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Passer en 2D"].waitForExistence(timeout: 10))
    }

    func testRefusingThePositionKeepsTheDemos() {
        let app = launch(allowing: false)
        XCTAssertTrue(app.staticTexts["Position désactivée"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Ouvrir les réglages"].exists)
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = "refus"
        picture.lifetime = .keepAlways
        add(picture)
        app.buttons["Choisir un lieu de démonstration"].tap()
        app.buttons["Paris, Champs-Élysées"].tap()
        XCTAssertTrue(app.buttons["Lecture"].waitForExistence(timeout: 10))
    }
}
