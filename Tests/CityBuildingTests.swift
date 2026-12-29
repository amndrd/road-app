import CoreLocation
import XCTest
@testable import RoadApp

final class CityBuildingTests: XCTestCase {
    private func square(_ x: Double, _ y: Double, _ half: Double) -> [PlanePoint] {
        [(-1.0, -1.0), (1, -1), (1, 1), (-1, 1)].map { PlanePoint(x: x + $0.0 * half, y: y + $0.1 * half) }
    }

    private func building(_ polygons: [[[PlanePoint]]], id: Double = 7, height: Double = 20, type: String = "building") -> CityBuilding? {
        CityBuilding(id: id, height: height, base: 0, type: type, polygons: polygons)
    }

    private func wallLength(_ building: CityBuilding) -> Double {
        building.pieces.flatMap(\.walls).reduce(0) { $0 + ($1.1 - $1.0).length }
    }

    func testASimpleBuildingIsKeptWhole() throws {
        let simple = try XCTUnwrap(building([[square(0, 0, 10)]]))
        XCTAssertEqual(simple.pieces.count, 1)
        XCTAssertEqual(simple.pieces[0].outline, square(0, 0, 10))
        XCTAssertEqual(wallLength(simple), 80, accuracy: 1e-6)
    }

    /// La cour reste vide, et aucun mur n'apparaît là où l'on a coupé.
    func testACourtyardIsCutIntoTouchingPieces() throws {
        for reversed in [false, true] {
            let hole = reversed ? square(0, 0, 4).reversed() : square(0, 0, 4)
            let block = try XCTUnwrap(building([[square(0, 0, 10), hole]]))
            XCTAssertEqual(block.pieces.count, 2)
            XCTAssertEqual(block.area, 400 - 64, accuracy: 1e-6)
            XCTAssertEqual(wallLength(block), 80 + 32, accuracy: 1e-6)
            XCTAssertFalse(block.pieces.contains { Outline.contains(PlanePoint(x: 0, y: 0), $0.outline) })
            XCTAssertEqual(block.roof, "flat")
        }
    }

    func testSeveralCourtyardsInALShape() throws {
        let shape = [(0.0, 0.0), (60, 0), (60, 20), (20, 20), (20, 60), (0, 60)].map { PlanePoint(x: $0.0, y: $0.1) }
        let holes = [square(10, 10, 4), square(30, 10, 5), square(45, 10, 5), square(10, 45, 6)]
        let block = try XCTUnwrap(building([[shape] + holes]))
        let empty = holes.reduce(0) { $0 + Outline.area($1) }
        XCTAssertEqual(block.area, 2000 - empty, accuracy: 1e-6)
        XCTAssertEqual(wallLength(block), 240 + 32 + 40 + 40 + 48, accuracy: 1e-6)
        for hole in holes {
            XCTAssertFalse(block.pieces.contains { Outline.contains(Outline.center(hole), $0.outline) })
        }
    }

    func testTheSamePieceGivenTwiceIsDrawnOnce() throws {
        let twice = try XCTUnwrap(building([[square(0, 0, 10)], [square(0.2, 0, 9.8)], [square(30, 0, 5)]]))
        XCTAssertEqual(twice.pieces.count, 2)
    }

    func testNeighboursShareAWallWithoutWindows() throws {
        let a = try XCTUnwrap(building([[square(0, 0, 10)]], id: 1)), b = try XCTUnwrap(building([[square(20, 0, 10)]], id: 2))
        XCTAssertEqual(CityBuilding.sharedWalls([a, b]).count, 2, "le même mur, vu des deux côtés")
        let tower = try XCTUnwrap(building([[square(0, 0, 10).reversed()]], id: 3, height: 90))
        XCTAssertTrue(CityBuilding.sharedWalls([a, tower]).isEmpty, "une tour posée sur le même contour garde ses fenêtres")
        XCTAssertTrue(CityBuilding.sharedWalls([a]).isEmpty)
    }

    func testDesignsAreVariedAndStable() throws {
        XCTAssertEqual(building([[square(0, 0, 6)]], height: 7)?.design, .house)
        XCTAssertEqual(building([[square(0, 0, 6)]], height: 90)?.design, .tower)
        XCTAssertEqual(building([[square(0, 0, 6)]], type: "church")?.design, .civic)
        XCTAssertEqual(building([[square(0, 0, 25)]], height: 6)?.design, .hall)
        let street = (1...60).compactMap { building([[square(0, 0, 8)]], id: Double($0) * 10) }
        XCTAssertGreaterThan(Set(street.map { "\($0.design) \($0.roof)" }).count, 4)
        XCTAssertEqual(street.map(\.roof), (1...60).compactMap { building([[square(0, 0, 8)]], id: Double($0) * 10)?.roof })
    }

    func testRoofItemsOnlyOnRoofsWideEnough() {
        let wide = (1...40).compactMap { building([[square(0, 0, 12)]], id: Double($0), height: 40)?.roofItem(waterTanks: false) }
        XCTAssertGreaterThan(wide.count, 10)
        XCTAssertFalse(wide.contains { $0.model == "roof-tank" })
        XCTAssertTrue((1...40).allSatisfy { building([[square(0, 0, 5)]], id: Double($0), height: 40)?.roofItem(waterTanks: false) == nil })
    }

    func testATileContainsItsOwnCenter() {
        let tile = CityTile(z: 16, containing: .init(latitude: 50.8425, longitude: 4.3585))
        XCTAssertEqual([tile.x, tile.y], [33561, 21985])
        XCTAssertEqual(CityTile(z: 16, containing: tile.center), tile)
    }
}
