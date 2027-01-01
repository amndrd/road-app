import XCTest
@testable import RoadApp

final class CourtyardsTests: XCTestCase {
    private let origin = PlanePoint(x: 0, y: 0)

    private func box(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> [PlanePoint] {
        [(x, y), (x + w, y), (x + w, y + h), (x, y + h)].map { PlanePoint(x: $0.0, y: $0.1) }
    }

    /// Îlot de 120 m sur 70, bordé de maisons mitoyennes sur ses quatre côtés, entre quatre rues.
    private func block(depth: Double = 11, height: Double = 10, type: String = "house", width: Double = 120, tall: Double = 70) -> [CityBuilding] {
        var outlines: [[PlanePoint]] = []
        for x in stride(from: 0, to: width, by: 8) { outlines += [box(x, 0, 8, depth), box(x, tall - depth, 8, depth)] }
        for y in stride(from: depth, to: tall - depth, by: 8) {
            let h = min(8, tall - depth - y)
            outlines += [box(0, y, depth, h), box(width - depth, y, depth, h)]
        }
        return outlines.enumerated().compactMap { CityBuilding(id: Double($0.offset + 1), height: height, base: 0, type: type, polygons: [[$0.element]]) }
    }

    private func streets(width: Double = 120, tall: Double = 70) -> [Gardens.Road] {
        let (a, b, c, d) = (PlanePoint(x: -9, y: -9), PlanePoint(x: width + 9, y: -9), PlanePoint(x: width + 9, y: tall + 9), PlanePoint(x: -9, y: tall + 9))
        return [(a, b), (b, c), (c, d), (d, a)].map { .init(points: [$0.0, $0.1], half: 4.2, hasHedge: true) }
    }

    private func yards(_ buildings: [CityBuilding], closed: [[PlanePoint]] = [], tall: Double = 70, around place: PlanePoint = .init(x: 60, y: 35)) -> Courtyards {
        var yards = Courtyards()
        yards.update(buildings: buildings, roads: streets(tall: tall), closed: closed, around: place)
        return yards
    }

    func testTheHeartOfABlockOfHousesIsAGardenButNotItsPavement() {
        let found = yards(block())
        XCTAssertTrue(found.contains(.init(x: 60, y: 35)))
        for p in [PlanePoint(x: 60, y: -3), .init(x: -3, y: 35), .init(x: 60, y: -40), .init(x: 60, y: 5)] { XCTAssertFalse(found.contains(p)) }
        XCTAssertEqual(found.outlines().count, 1)
    }

    /// Une rangée dessinée d'un seul tenant compte comme des maisons ; un hangar, non.
    func testARowDrawnAsOneBuildingHasGardensToo() {
        func pair(_ depth: Double, _ type: String) -> Courtyards {
            let rows = [box(0, 0, 120, depth), box(0, 35 + depth, 120, depth)], tall = 35 + depth * 2
            return yards(rows.enumerated().compactMap { CityBuilding(id: Double($0.offset + 1), height: 8, base: 0, type: type, polygons: [[$0.element]]) }, tall: tall)
        }
        XCTAssertTrue(pair(10, "building").contains(.init(x: 60, y: 28)))
        XCTAssertTrue(pair(10, "industrial").grass.isEmpty)
        XCTAssertTrue(pair(30, "building").grass.isEmpty)
    }

    /// Ce qu'on peint touche les murs et passe dessous, sans jamais ressortir côté rue.
    func testTheLawnRunsUnderTheWallsButNeverReachesTheStreet() {
        let found = yards(block())
        XCTAssertTrue(found.grass.isSubset(of: found.lawn))
        XCTAssertTrue(found.lawn.contains(.init(PlanePoint(x: 60, y: 9), Courtyards.step)))
        for c in found.lawn {
            let p = PlanePoint(x: (Double(c.x) + 0.5) * Courtyards.step, y: (Double(c.y) + 0.5) * Courtyards.step)
            XCTAssertTrue(1...119 ~= p.x && 1...69 ~= p.y)
        }
    }

    /// Une porte cochère ou une maison absente ne transforme pas tout le jardin en trottoir.
    func testAGapBetweenTwoHousesKeepsTheGarden() {
        XCTAssertTrue(yards(block().filter { $0.center != .init(x: 60, y: 5.5) && $0.id != 15 }).contains(.init(x: 60, y: 40)))
    }

    func testOfficesTowersSchoolsAndNarrowCourtsStayPaved() {
        XCTAssertTrue(yards(block(height: 14, type: "office")).grass.isEmpty)
        XCTAssertTrue(yards(block(height: 28)).grass.isEmpty)
        XCTAssertTrue(yards(block(), closed: [box(-5, -5, 130, 80)]).grass.isEmpty)
        XCTAssertTrue(yards(block(tall: 27), tall: 27).grass.isEmpty)
    }

    func testAnOpenSquareIsNotAGarden() {
        XCTAssertTrue(yards(block().filter { $0.center.y < 12 }).grass.isEmpty)
    }

    /// Le jardin reste quand la voiture avance, même quand l'îlot n'est plus lu qu'à moitié.
    func testTheGardenDoesNotMoveOrVanish() {
        var found = yards(block())
        let first = found.grass
        for place in [PlanePoint(x: 91, y: 52), .init(x: 560, y: 35)] {
            found.update(buildings: block(), roads: streets(), closed: [], around: place)
            XCTAssertEqual(found.grass, first)
        }
    }

    func testTreesAndHedgesStayInsideTheGarden() {
        let houses = block(), found = yards(houses), place = PlanePoint(x: 60, y: 35)
        let decor = found.decor(buildings: houses, villas: [], taken: [], around: place)
        XCTAssertGreaterThan(decor.plants.count, 8)
        XCTAssertGreaterThan(decor.hedges.count, 1)
        XCTAssertLessThan(decor.hedges.count, houses.count / 2)
        XCTAssertTrue((decor.plants.map(\.point) + decor.hedges.flatMap { $0 }).allSatisfy(found.contains))
        // Là où `Gardens` a déjà tout planté, rien de plus.
        let none = found.decor(buildings: houses, villas: Set(houses.map(\.id)), taken: [], around: place)
        XCTAssertTrue(none.plants.isEmpty && none.hedges.isEmpty)
    }
}
