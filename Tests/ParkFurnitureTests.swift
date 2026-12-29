import XCTest
@testable import RoadApp

final class ParkFurnitureTests: XCTestCase {
    private func square(_ x: Double, _ y: Double, _ side: Double) -> [PlanePoint] {
        [.init(x: x, y: y), .init(x: x + side, y: y), .init(x: x + side, y: y + side), .init(x: x, y: y + side)]
    }
    private let origin = PlanePoint(x: 0, y: 0)

    func testFurnitureStaysInsideTheParkAndOffRoadsAndPaths() {
        let park = square(-100, -100, 200)
        let path = [PlanePoint(x: -90, y: 0), .init(x: 90, y: 0)], road = [PlanePoint(x: 50, y: -300), .init(x: 50, y: 300)]
        let items = ParkFurniture.place(parks: [[park]], paths: [path], roads: [road], around: origin)
        XCTAssertTrue(items.contains { $0.model == "park-bench" })
        XCTAssertTrue(items.contains { $0.model == "park-bush" })
        for item in items {
            XCTAssertTrue(Outline.contains(item.point, park))
            XCTAssertGreaterThan(abs(item.point.x - 50), 10, "trop près de la route")
            let nearest = PlanePoint(x: min(max(item.point.x, -90), 90), y: 0)
            XCTAssertGreaterThan((item.point - nearest).length, 2.5, "sur l'allée")
        }
    }

    func testFountainsOnlyInParkPonds() {
        let pond = square(10, 10, 12), roadside = square(400, 10, 12)
        let items = ParkFurniture.place(parks: [[square(-100, -100, 200)]], paths: [], water: [[pond], [roadside]], around: origin)
        let fountains = items.filter { $0.model == "park-fountain" }
        XCTAssertEqual(fountains.count, 1)
        XCTAssertTrue(fountains.allSatisfy { Outline.contains($0.point, pond) })
        XCTAssertFalse(items.contains { $0.model != "park-fountain" && Outline.contains($0.point, pond) })
    }

    func testPlacesAreAlwaysTheSame() {
        let place = { ParkFurniture.place(parks: [[self.square(-100, -100, 200)]], paths: [], around: self.origin).map { [$0.point.x, $0.point.y, $0.size] } }
        XCTAssertEqual(place(), place())
    }

    func testAPondCutInTwoGetsOneFountain() {
        let items = ParkFurniture.place(parks: [[square(-100, -100, 200)]], paths: [], water: [[square(0, 0, 20)], [square(20, 0, 20)]], around: origin)
        XCTAssertEqual(items.filter { $0.model == "park-fountain" }.count, 1)
    }
}
