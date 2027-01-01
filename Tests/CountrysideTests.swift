import XCTest
@testable import RoadApp

final class CountrysideTests: XCTestCase {
    private let origin = PlanePoint(x: 0, y: 0)

    private func square(_ x: Double, _ y: Double, _ half: Double) -> [PlanePoint] {
        [(-1.0, -1.0), (1, -1), (1, 1), (-1, 1)].map { PlanePoint(x: x + $0.0 * half, y: y + $0.1 * half) }
    }

    private func house(_ x: Double, _ y: Double, half: Double = 6) -> CityBuilding? {
        CityBuilding(id: x * 1000 + y, height: 8, base: 0, type: "house", polygons: [[square(x, y, half)]])
    }

    private func isGrass(_ country: Countryside, _ x: Double, _ y: Double) -> Bool {
        country.grass.contains(.init(PlanePoint(x: x, y: y), Countryside.step))
    }

    /// Quartier serré à l'ouest, rien à l'est.
    private var town: [CityBuilding] {
        stride(from: -800.0, through: 0, by: 40).flatMap { x in stride(from: -600.0, through: 600, by: 40).compactMap { house(x, $0, half: 9) } }
    }

    func testEmptyLandIsGrassAndTownIsNot() {
        var country = Countryside()
        country.update(buildings: town, highways: [], closed: [], isKnown: { _ in true }, around: origin, radius: 800)
        XCTAssertTrue(isGrass(country, 600, 0))
        XCTAssertFalse(isGrass(country, -400, 0))
        XCTAssertFalse(isGrass(country, -380, 20), "une petite place reste pavée")
    }

    func testNothingIsPaintedWhereTheMapIsNotLoaded() {
        var country = Countryside()
        country.update(buildings: [], highways: [], closed: [], isKnown: { $0.x < 0 }, around: origin, radius: 400)
        XCTAssertTrue(isGrass(country, -200, 0))
        XCTAssertFalse(isGrass(country, 200, 0))
    }

    func testAirportsNeverTurnGreenAndEmptyWorksOnlyBesideAField() {
        var country = Countryside()
        country.update(buildings: [], highways: [], fields: [square(0, 0, 100)], closed: [square(-400, 0, 100)], works: [square(300, 0, 200)],
                       isKnown: { _ in true }, around: origin, radius: 700)
        XCTAssertFalse(isGrass(country, -400, 0))
        XCTAssertTrue(isGrass(country, 110, 10), "au bord du champ")
        XCTAssertFalse(isGrass(country, 350, 10), "au cœur de la zone d'activité")
    }

    func testOutlinesKeepAHoleAroundAHouse() throws {
        var country = Countryside()
        country.update(buildings: [try XCTUnwrap(house(10, 10))], highways: [], closed: [], isKnown: { _ in true }, around: origin, radius: 400)
        let shapes = country.outlines()
        XCTAssertEqual(shapes.count, 1)
        XCTAssertEqual(shapes.first?.count, 2)
        XCTAssertTrue(Outline.contains(.init(x: 10, y: 10), try XCTUnwrap(shapes.first?.last)))
    }

    func testTreesStayInTheWoodAndOffTheRoad() {
        let wood = square(0, 0, 150), road = Gardens.Road(points: [.init(x: 0, y: -300), .init(x: 0, y: 300)], half: 4, hasHedge: false)
        let plants = { Countryside.plants(woods: [[wood]], fields: [], roads: [road], buildings: [], water: [], around: self.origin) }
        let trees = plants()
        XCTAssertGreaterThan(trees.count, 50)
        XCTAssertLessThanOrEqual(trees.count, 260)
        XCTAssertTrue(trees.allSatisfy { Outline.contains($0.point, wood) && abs($0.point.x) > 7 })
        XCTAssertEqual(trees.map(\.point), plants().map(\.point))
    }

    func testAWallIsCutWhereItCrossesTheRoad() {
        let road = Gardens.Road(points: [.init(x: 0, y: -100), .init(x: 0, y: 100)], half: 4, hasHedge: false)
        let parts = Countryside.split([.init(x: -50, y: 0), .init(x: 50, y: 0)], outside: Countryside.Asphalt([road], around: origin, radius: 300), margin: 3)
        XCTAssertEqual(parts.count, 2)
        XCTAssertTrue(parts.joined().allSatisfy { abs($0.x) >= 7 })
        // Au mètre près : la haie continue jusqu'au bord de la rue.
        XCTAssertLessThan(parts.joined().map { abs($0.x) }.min() ?? 99, 9.1)
    }

    /// Une haie qui passe d'un jardin à une pelouse prend les deux couleurs, et ses bouts sur les pavés ne dépassent pas.
    func testALineTakesTheColourOfTheGroundItCrosses() {
        let line = (0...20).map { PlanePoint(x: Double($0), y: 0) }
        let ground: (PlanePoint) -> String? = { 5..<10 ~= $0.x ? "garden" : 10...15 ~= $0.x ? "lawn" : nil }
        let runs = Countryside.runs(along: line, reach: .infinity, otherwise: "paving", ground: ground)
        XCTAssertEqual(runs.map(\.0), ["garden", "lawn"])
        XCTAssertEqual(runs.first?.1.first?.x, 0)
        XCTAssertEqual(runs.last?.1.last?.x, 20)
        // Une clôture, grise, ne déborde que de peu sur les pavés.
        XCTAssertEqual(Countryside.runs(along: line, reach: 2, otherwise: nil, ground: ground).first?.1.first?.x, 3)
        // Sans aucune herbe, la haie prend la couleur des pavés et la clôture reste.
        XCTAssertEqual(Countryside.runs(along: line, reach: .infinity, otherwise: "paving") { _ in nil }.map(\.0), ["paving"])
        XCTAssertTrue(Countryside.runs(along: line, reach: 8, otherwise: nil) { _ in nil }.isEmpty)
    }
}
