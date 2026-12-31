import XCTest

/// Manipule la carte dans quatre villes et vérifie qu'aucun immeuble ne disparaît ni ne reste coupé.
final class CityTests: XCTestCase {
    func testSeattle() { explore("seattle", skip: 90) }
    func testBrussels() { explore("bruxelles", skip: 40) }
    func testParis() { explore("paris", skip: 40) }
    func testNewYork() { explore("new-york", skip: 40) }

    private func explore(_ city: String, skip: Int) {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-route", city, "-skip", "\(skip)", "-controle", "YES"]
        app.launch()
        XCTAssertTrue(app.buttons["Lecture"].waitForExistence(timeout: 15))
        let report = app.staticTexts["controle-ville"]
        XCTAssertTrue(report.waitForExistence(timeout: 15))
        // Laisse arriver le premier quartier : certains départs, sur autoroute, ne montrent encore aucun immeuble.
        XCTAssertTrue(wait(for: report, upTo: 25) { $0["relevés", default: 0] > 8 }, "Aucun relevé : \(report.label)")

        let window = app.windows.firstMatch
        func drag(_ from: CGVector, _ to: CGVector) {
            app.coordinate(withNormalizedOffset: from).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: to))
        }
        drag(.init(dx: 0.8, dy: 0.5), .init(dx: 0.2, dy: 0.45))
        window.pinch(withScale: 0.5, velocity: -1.5)
        drag(.init(dx: 0.5, dy: 0.35), .init(dx: 0.5, dy: 0.7))
        window.rotate(0.8, withVelocity: 1.5)
        window.pinch(withScale: 1.7, velocity: 1.5)
        drag(.init(dx: 0.2, dy: 0.4), .init(dx: 0.8, dy: 0.6))
        // On finit sur une vue large, avec beaucoup d'immeubles à vérifier.
        window.pinch(withScale: 0.4, velocity: -1.5)
        // Le simulateur recule parfois trop : sous le zoom 15, la ville n'a volontairement plus de façades.
        for _ in 0..<4 {
            Thread.sleep(forTimeInterval: 1.5)
            if numbers(report.label)["zoom", default: 0] >= 155 { break }
            window.pinch(withScale: 1.7, velocity: 1.5)
        }

        // Une fois la carte posée, presque tous les immeubles visibles ont leurs fenêtres, et aucun n'est coupé.
        let isComplete = wait(for: report, upTo: 15) {
            $0["visibles", default: 0] > 30 && $0["coupés"] == 0
                && Double($0["façades", default: 0]) > Double($0["visibles", default: 0]) * 0.8
        }
        let text = report.label
        print("VILLE", city, text)
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = city
        picture.lifetime = .keepAlways
        add(picture)
        let final = numbers(text)
        XCTAssertTrue(isComplete, "Ville incomplète : \(text)")
        XCTAssertGreaterThan(final["relevés", default: 0], 10, text)
        XCTAssertGreaterThan(final["immeubles", default: 0], 50, text)
        // Interrogée, la carte oublie parfois de citer quelques volumes pourtant dessinés. Le défaut d'origine
        // en effaçait 13 en moyenne, et jusqu'à 121.
        XCTAssertLessThanOrEqual(final["absents", default: .max], 5, "Des immeubles ont disparu pendant les gestes : \(text)")
        // Le simulateur est moins régulier qu'un iPhone : on n'arrête ici que les vrais blocages.
        XCTAssertLessThan(final["pire", default: .max], 1000, "La carte s'est figée : \(text)")
    }

    private func wait(for report: XCUIElement, upTo seconds: TimeInterval, until isGood: ([String: Int]) -> Bool) -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if isGood(numbers(report.label)) { return true }
            Thread.sleep(forTimeInterval: 0.5)
        }
        return false
    }

    private func numbers(_ text: String) -> [String: Int] {
        let words = text.split(separator: " ")
        var result: [String: Int] = [:]
        for (name, value) in zip(words, words.dropFirst()) { if let value = Int(value) { result[String(name)] = value } }
        return result
    }
}
