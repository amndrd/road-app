import XCTest
@testable import RoadApp

final class GardensTests: XCTestCase {
    private let origin = PlanePoint(x: 0, y: 0)

    private func box(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> [PlanePoint] {
        [(x, y), (x + w, y), (x + w, y + h), (x, y + h)].map { PlanePoint(x: $0.0, y: $0.1) }
    }

    /// Maisons de part et d'autre d'une rue droite, tous les `gap` mètres.
    private func street(gap: Double, side: Double, type: String = "building") -> [CityBuilding] {
        var id = 0.0
        return stride(from: -300.0, to: 300, by: gap).flatMap { (x: Double) -> [CityBuilding] in
            let rows: [Double] = [14, -14 - side, 14 + gap, -14 - side - gap]
            return rows.map { (y: Double) -> CityBuilding in
                id += 1
                return CityBuilding(id: id, height: 7, base: 0, type: type, polygons: [[box(x, y, side, side)]])!
            }
        }
    }

    private let road = Gardens.Road(points: [.init(x: -400, y: 0), .init(x: 400, y: 0)], half: 4, hasHedge: true)

    func testVillasGetGrassHedgesAndTrees() {
        let homes = street(gap: 34, side: 11), pitch = box(60, 60, 40, 40), pool = box(-20, 80, 8, 4)
        let gardens = Gardens.grow(buildings: homes, roads: [road], closed: [pitch], water: [pool], trees: [.init(x: 30, y: 90)], around: origin)
        XCTAssertEqual(gardens.homes.count, homes.count)
        XCTAssertGreaterThan(gardens.hedges.count, 4)
        XCTAssertGreaterThan(gardens.plants.filter { $0.model.hasPrefix("tree") }.count, 40)
        XCTAssertEqual(gardens.pools, [pool])
        for plant in gardens.plants {
            XCTAssertGreaterThan(abs(plant.point.y), 6, "sur la rue")
            XCTAssertFalse(homes.contains { Outline.distance(plant.point, $0.pieces[0].outline) < 2.3 }, "dans un mur")
            XCTAssertFalse(Outline.contains(plant.point, pitch) || Outline.contains(plant.point, pool))
        }
        for p in gardens.hedges.flatMap({ $0 }) { XCTAssertEqual(abs(p.y), 6.6, accuracy: 0.01, "au bord de la rue") }
    }

    /// Le même endroit garde ses arbres quand la voiture avance.
    func testPlantsDoNotMove() {
        let homes = street(gap: 34, side: 11)
        func trees(_ x: Double) -> [Gardens.Plant] {
            Gardens.grow(buildings: homes, roads: [road], closed: [], trees: [], around: .init(x: x, y: 0)).plants.filter { abs($0.point.x) < 150 && abs($0.point.y) < 90 }
        }
        XCTAssertFalse(trees(0).isEmpty)
        XCTAssertEqual(trees(0), trees(60))
    }

    /// Pavillons serrés mais séparés : des jardins. Les mêmes, mitoyens : des pavés.
    func testDetachedHousesKeepTheirGardens() {
        func homes(_ gap: Double) -> Int {
            Gardens.grow(buildings: street(gap: gap, side: 11), roads: [road], closed: [], trees: [], around: origin).homes.count
        }
        XCTAssertGreaterThan(homes(18), 100)
        XCTAssertEqual(homes(11), 0)
    }

    func testDenseStreetsAndWorkplacesStayPaved() {
        for buildings in [street(gap: 11, side: 11), street(gap: 60, side: 30, type: "industrial")] {
            let gardens = Gardens.grow(buildings: buildings, roads: [road], closed: [], trees: [], around: origin)
            // Au bout de la rue, il n'y a plus de voisins : on ne regarde que le milieu.
            let middle = Set(buildings.filter { abs($0.center.x) < 150 }.map(\.id))
            XCTAssertTrue(gardens.homes.isDisjoint(with: middle))
            XCTAssertFalse(gardens.plants.contains { abs($0.point.x) < 100 && abs($0.point.y) < 25 })
        }
    }
}
