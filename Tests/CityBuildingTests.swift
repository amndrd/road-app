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

    /// Une gare ou un parking d'un seul niveau n'est pas une dalle nue ; une petite remise, si.
    func testLowWideBuildingsGetOpeningsAndRoofItems() throws {
        let hall = try XCTUnwrap(building([[square(0, 0, 50)]], height: 3, type: "parking"))
        XCTAssertTrue(hall.hasWindows)
        let items = hall.roofItems(waterTanks: false)
        XCTAssertTrue(2...12 ~= items.count)
        XCTAssertTrue(items.allSatisfy { Outline.contains($0.point, square(0, 0, 50)) })
        XCTAssertFalse(try XCTUnwrap(building([[square(0, 0, 4)]], height: 3)).hasWindows)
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

    private func rectangle(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double) -> [PlanePoint] {
        [(x0, y0), (x1, y0), (x1, y1), (x0, y1)].map { PlanePoint(x: $0.0, y: $0.1) }
    }

    /// La carte coupe un immeuble au bord de ses carrés, avec un petit chevauchement.
    func testABuildingCutByTheMapIsMadeWholeAgain() throws {
        let whole = try XCTUnwrap(building([[rectangle(0, 0, 32, 20)], [rectangle(28, 0, 60, 20)]]))
        XCTAssertEqual(whole.pieces.count, 1)
        XCTAssertEqual(whole.area, 1200, accuracy: 0.5)
        XCTAssertEqual(wallLength(whole), 160, accuracy: 0.5, "aucun mur là où la carte a coupé")
    }

    /// Les deux moitiés arrivent parfois à des moments différents, et la seconde peut être la plus petite.
    func testHalvesReadLaterAreAdded() throws {
        let large = try XCTUnwrap(building([[rectangle(0, 0, 50, 20)]])), small = try XCTUnwrap(building([[rectangle(48, 0, 60, 20)]]))
        for (a, b) in [(large, small), (small, large)] {
            let whole = a.merging(b)
            XCTAssertEqual(whole.area, 1200, accuracy: 0.5)
            XCTAssertEqual(whole.merging(small).area, 1200, accuracy: 0.5)
            XCTAssertEqual(whole.pieces.count, 1)
        }
    }

    func testACourtyardCutByTheMapStaysOpen() throws {
        func half(_ side: Double) -> [[PlanePoint]] {
            [[(-1.0, -20.0), (20, -20), (20, 20), (-1, 20), (-1, 8), (8, 8), (8, -8), (-1, -8)].map { PlanePoint(x: $0.0 * side, y: $0.1) }]
        }
        let block = try XCTUnwrap(building([half(1), half(-1)]))
        XCTAssertEqual(block.shape.count, 1)
        XCTAssertEqual(block.shape[0].count, 2)
        XCTAssertEqual(block.area, 1600 - 256, accuracy: 1)
        XCTAssertFalse(block.pieces.contains { Outline.contains(PlanePoint(x: 0, y: 0), $0.outline) })
    }

    /// La façade dépasse partout le volume simple, sauf contre un voisin aussi haut.
    func testTheFacadeWrapsThePlainVolume() throws {
        let a = try XCTUnwrap(building([[square(0, 0, 10)]], id: 1)), b = try XCTUnwrap(building([[square(20, 0, 10)]], id: 2))
        let alone = a.wrapped(a.pieces[0], neighbours: CityBuilding.wallHeights([a]))
        XCTAssertEqual(Outline.area(alone.outline), pow(20 + 2 * CityBuilding.skin, 2), accuracy: 1e-6)
        XCTAssertEqual(alone.walls.count, 4)
        let beside = a.wrapped(a.pieces[0], neighbours: CityBuilding.wallHeights([a, b]))
        XCTAssertEqual(beside.outline.map(\.x).max()!, 10, accuracy: 1e-6)
        XCTAssertGreaterThan(a.facadeHeight, a.height)
    }

    /// La carte refuse un immeuble entier pour un décrochement minuscule.
    func testTinyNotchesAreSmoothedAway() throws {
        let notched: [PlanePoint] = [.init(x: 0, y: 0), .init(x: 10, y: 0), .init(x: 10, y: 0.2), .init(x: 20, y: 0.2), .init(x: 20, y: 15), .init(x: 0, y: 15)]
        let a = try XCTUnwrap(building([[notched]], id: 1))
        for attempt in CityBuilding.outlines.indices {
            let skin = a.wrapped(a.pieces[0], neighbours: CityBuilding.wallHeights([a]), attempt: attempt)
            XCTAssertEqual(skin.outline.count, 4)
            XCTAssertEqual(skin.walls.count, 4)
            XCTAssertEqual(Outline.area(skin.outline), 300, accuracy: 45)
        }
    }

    /// Un immeuble à cheval est partagé entre ses carrés, sans mur au milieu.
    func testABuildingOnABorderIsSharedBetweenTiles() throws {
        let plane = LocalPlane(origin: .init(latitude: 47.6, longitude: -122.33))
        let home = CityTile(z: 15, containing: plane.origin), box = home.box(in: plane), next = CityTile(z: 15, x: home.x + 1, y: home.y)
        let (x, y) = (box.high.x, (box.low.y + box.high.y) / 2)
        let block = try XCTUnwrap(building([[rectangle(x - 30, y, x + 10, y + 20)]]))
        let changed = CityTile.fill([home: [:], next: [:]], with: [7: block], plane: plane)
        XCTAssertEqual(Set(changed.keys), [home, next])
        XCTAssertEqual(Outline.area(Outline.clipped(block.pieces[0].outline, to: box)), 600, accuracy: 0.01)
        XCTAssertEqual(Outline.area(Outline.clipped(block.pieces[0].outline, to: next.box(in: plane))), 200, accuracy: 0.01)
        let walls = block.pieces[0].walls.compactMap { Outline.clipped($0, to: box) }
        XCTAssertEqual(walls.reduce(0) { $0 + ($1.1 - $1.0).length }, 80, accuracy: 0.01)
    }

    /// Même seul nouveau d'un quartier déjà rempli, un immeuble à cheval reçoit ses deux moitiés de façade.
    func testASharedBuildingNeverWaitsForItsOtherHalf() throws {
        let plane = LocalPlane(origin: .init(latitude: 47.6, longitude: -122.33))
        let home = CityTile(z: 15, containing: plane.origin), box = home.box(in: plane), next = CityTile(z: 15, x: home.x + 1, y: home.y)
        let y = (box.low.y + box.high.y) / 2
        let street = Dictionary(uniqueKeysWithValues: try (1...100).map {
            (Double($0 + 100), try XCTUnwrap(building([[square(box.high.x - 100, y, 5)]], id: Double($0 + 100))))
        })
        let shared = try XCTUnwrap(building([[rectangle(box.high.x - 30, y, box.high.x + 10, y + 20)]]))
        let inside = try XCTUnwrap(building([[rectangle(box.high.x - 60, y, box.high.x - 40, y + 20)]]))
        let changed = CityTile.fill([home: street, next: [7: shared]], with: [7: shared], plane: plane)
        XCTAssertNotNil(changed[home]?[7])
        XCTAssertTrue(CityTile.fill([home: street, next: [:]], with: [7: inside], plane: plane).isEmpty, "un seul de plus peut attendre")
    }

    func testTheMostPreciseOutlineIsKept() throws {
        let rough = try XCTUnwrap(building([[rectangle(0, 0, 20, 20)]]))
        let fine = try XCTUnwrap(building([[[(0.0, 0.0), (20, 0), (20, 19), (19, 20), (0, 20)].map { PlanePoint(x: $0.0, y: $0.1) }]]))
        XCTAssertEqual(rough.merging(fine).corners, 5)
        XCTAssertEqual(fine.merging(rough).corners, 5)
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
        let street = (1...60).compactMap { building([[square(0, 0, 6)]], id: Double($0) * 10, height: 7) }
        XCTAssertEqual(Set(street.map(\.roof)), ["gabled", "hipped"])
        XCTAssertEqual(street.map(\.roof), (1...60).compactMap { building([[square(0, 0, 6)]], id: Double($0) * 10, height: 7)?.roof })
    }

    func testRoofItemsOnlyOnRoofsWideEnough() {
        let wide = (1...40).compactMap { building([[square(0, 0, 12)]], id: Double($0), height: 40)?.roofItem(waterTanks: false) }
        XCTAssertGreaterThan(wide.count, 5)
        XCTAssertEqual(Set(wide.map(\.model)), ["roof-unit"], "pas de jardins sur les toits")
        XCTAssertFalse(wide.contains { $0.model == "roof-tank" })
        XCTAssertTrue((1...40).allSatisfy { building([[square(0, 0, 5)]], id: Double($0), height: 40)?.roofItem(waterTanks: false) == nil })
    }

    func testATileContainsItsOwnCenter() {
        let tile = CityTile(z: 16, containing: .init(latitude: 50.8425, longitude: 4.3585))
        XCTAssertEqual([tile.x, tile.y], [33561, 21985])
        XCTAssertEqual(CityTile(z: 16, containing: tile.center), tile)
    }
}
