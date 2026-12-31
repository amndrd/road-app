import XCTest
@testable import RoadApp

@MainActor
final class MapThemeTests: XCTestCase {
    /// Repeindre un modèle ne change que ses couleurs : les formes restent identiques, octet pour octet.
    func testPaintingAModelKeepsItsShape() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "tree-leafy", withExtension: "glb"))
        let original = try Data(contentsOf: url)
        let painted = try XCTUnwrap(ModelPaint.painted(original, ["Leaf": 0xFFFFFF]))
        XCTAssertEqual(try factor("Leaf", painted), [1, 1, 1, 1])
        XCTAssertEqual(try factor("Bark", painted), try factor("Bark", original))
        XCTAssertEqual(shapes(painted), shapes(original))
        XCTAssertEqual(number(painted, 8), painted.count)
        XCTAssertEqual(painted.count % 4, 0)
        XCTAssertNil(ModelPaint.painted(Data([1, 2, 3]), ["Leaf": 0]))
    }

    /// De jour, les gris clairs de la carte restent clairs ; de nuit, ils deviennent bleus.
    func testGreysFollowTheTheme() {
        let day = MapTheme.ivory.palette.replace(red: 0.9, green: 0.9, blue: 0.9)
        let night = MapTheme.night.palette.replace(red: 0.9, green: 0.9, blue: 0.9)
        XCTAssertEqual(day.0, 0.9, accuracy: 0.001)
        XCTAssertLessThan(night.0, 0.2)
    }

    /// Trois teintes imposées par Mapbox, corrigées de jour : aéroport bleu, bordures beiges, haies grises.
    func testDayFixesTheColorsMapboxImposes() {
        let day = MapTheme.mist.palette
        XCTAssertTrue(day.replace(red: 0.867, green: 0.914, blue: 0.992) == day.airport)
        XCTAssertTrue(day.replace(red: 0.95, green: 0.925, blue: 0.88) == (day.edge ?? (0, 0, 0)))
        XCTAssertTrue(day.replace(red: 0.3, green: 0.29, blue: 0.28) == day.hedge)
        // Le sol, les routes, l'eau et les marquages gardent leur couleur.
        XCTAssertTrue(day.replace(red: 0.90, green: 0.92, blue: 0.965) == (0.90, 0.92, 0.965))
        XCTAssertTrue(day.replace(red: 0.62, green: 0.70, blue: 0.84) == (0.62, 0.70, 0.84))
        XCTAssertTrue(day.replace(red: 0.525, green: 0.75, blue: 0.918) == (0.525, 0.75, 0.918))
        XCTAssertTrue(day.replace(red: 1, green: 1, blue: 1) == (1, 1, 1))
    }

    /// Chaque style se lit bien, de jour comme de nuit : textes, boutons et itinéraire sur la route.
    func testEveryStyleIsReadable() {
        var names: Set<String> = []
        for look in MapLook.allCases {
            for theme in [look.theme(isDay: true), look.theme(isDay: false)] {
                XCTAssertTrue(names.insert(theme.name).inserted, "Deux thèmes portent le nom \(theme.name).")
                XCTAssertEqual([theme.buildings.count, theme.roofs.count, theme.volumes.count], [4, 4, 4], theme.name)
                XCTAssertGreaterThan(contrast(theme.controlText, theme.control), 7, "\(theme.name) : boutons")
                XCTAssertGreaterThan(contrast(.white, theme.currentStreet), 4, "\(theme.name) : rue actuelle")
                XCTAssertGreaterThan(contrast(theme.turnBubbleText, theme.turnBubble), 4.5, "\(theme.name) : virage")
                XCTAssertGreaterThan(contrast(theme.sideStreetText, theme.sideStreet), 4.5, "\(theme.name) : rue voisine")
                XCTAssertGreaterThan(contrast(theme.placeText, theme.land), 4.5, "\(theme.name) : villes")
                XCTAssertGreaterThan(contrast(theme.onAccent, theme.route), 3, "\(theme.name) : bouton principal")
                XCTAssertGreaterThan(contrast(theme.route, theme.street), 1.5, "\(theme.name) : itinéraire")
            }
        }
    }

    /// Le nom de la rue actuelle, abrégé par la carte, ne doit pas réapparaître à côté de la voiture.
    func testTheCurrentStreetIsFoundUnderItsShortName() {
        for (street, onMap) in [("West 33rd Street", "W 33rd St"), ("Avenue de la Grande Armée", "Av. de la Grande Armée"),
                                ("Route des Crêtes", "Rte des Crêtes"), ("Rue Royale", "Rue Royale"), ("7th Avenue", "7th Ave")] {
            XCTAssertTrue(onMap.contains(MapScene.mapName(of: street)), street)
        }
        XCTAssertFalse("Rue Rude".contains(MapScene.mapName(of: "Avenue de la Grande Armée")))
    }

    /// Marquages lisibles sur les routes claires de « Classique », sans teinter la route ni le sol.
    func testClassicMarkingsStandOut() {
        let rules = MapTheme.classicDay.palette
        XCTAssertLessThan(rules.replace(red: 0.87, green: 0.87, blue: 0.87).0, 0.7)
        XCTAssertGreaterThan(rules.replace(red: 0.953, green: 0.961, blue: 0.973).0, 0.9)
        XCTAssertGreaterThan(rules.replace(red: 0.867, green: 0.882, blue: 0.906).0, 0.85)
    }

    /// Contraste entre deux couleurs, de 1 à 21, selon la règle des pages web accessibles.
    private func contrast(_ a: UIColor, _ b: UIColor) -> Double {
        func light(_ color: UIColor) -> Double {
            var (r, g, b, alpha) = (CGFloat.zero, CGFloat.zero, CGFloat.zero, CGFloat.zero)
            color.getRed(&r, green: &g, blue: &b, alpha: &alpha)
            let parts = [r, g, b].map { c in c <= 0.04045 ? Double(c) / 12.92 : pow((Double(c) + 0.055) / 1.055, 2.4) }
            return 0.2126 * parts[0] + 0.7152 * parts[1] + 0.0722 * parts[2]
        }
        let values = [light(a), light(b)].sorted()
        return (values[1] + 0.05) / (values[0] + 0.05)
    }

    private func number(_ data: Data, _ at: Int) -> Int { (0..<4).reduce(0) { $0 | Int(data[at + $1]) << (8 * $1) } }
    private func shapes(_ data: Data) -> Data { Data(data.dropFirst(20 + number(data, 12))) }

    private func factor(_ name: String, _ data: Data) throws -> [Double] {
        let json = try JSONSerialization.jsonObject(with: data.dropFirst(20).prefix(number(data, 12))) as? [String: Any]
        let material = (json?["materials"] as? [[String: Any]])?.first { $0["name"] as? String == name }
        return try XCTUnwrap((material?["pbrMetallicRoughness"] as? [String: Any])?["baseColorFactor"] as? [Double])
    }
}
