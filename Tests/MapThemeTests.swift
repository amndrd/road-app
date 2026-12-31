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

    private func number(_ data: Data, _ at: Int) -> Int { (0..<4).reduce(0) { $0 | Int(data[at + $1]) << (8 * $1) } }
    private func shapes(_ data: Data) -> Data { Data(data.dropFirst(20 + number(data, 12))) }

    private func factor(_ name: String, _ data: Data) throws -> [Double] {
        let json = try JSONSerialization.jsonObject(with: data.dropFirst(20).prefix(number(data, 12))) as? [String: Any]
        let material = (json?["materials"] as? [[String: Any]])?.first { $0["name"] as? String == name }
        return try XCTUnwrap((material?["pbrMetallicRoughness"] as? [String: Any])?["baseColorFactor"] as? [Double])
    }
}
