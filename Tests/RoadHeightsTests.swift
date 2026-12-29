import CoreLocation
import XCTest
@testable import RoadApp

final class RoadHeightsTests: XCTestCase {
    /// Route droite de 200 m vers le nord.
    private let path = RoutePath(coordinates: [.init(latitude: 47, longitude: -122), .init(latitude: 47.0018, longitude: -122)])!

    private func strip(from south: Double, to north: Double, curve: Int?) -> RoadSurfaces.Surface {
        let ring = [(-5.0, south), (5, south), (5, north), (-5, north), (-5, south)].map { PlanePoint(x: $0.0, y: $0.1) }
        return .init(rings: [ring], curve: curve)
    }

    private func curve(_ heights: [(Double, Double)]) -> RoadSurfaces.Curve {
        .init(points: heights.enumerated().map { ($0.offset, PlanePoint(x: 0, y: $0.element.0), $0.element.1) })
    }

    func testABridgeAboveDoesNotLiftTheRoute() {
        let surfaces = RoadSurfaces(surfaces: [strip(from: -10, to: 210, curve: nil), strip(from: 90, to: 110, curve: 1)],
                                    curves: [1: .init(fixedHeight: 5)])
        var heights = RouteHeights()
        heights.update(from: 0, to: 200, path: path, surfaces: surfaces)
        for d in stride(from: 0.0, through: 196, by: 4) { XCTAssertEqual(heights.height(at: d), 0, "à \(d) m") }
        XCTAssertEqual(surfaces.heights(at: PlanePoint(x: 0, y: 100)), [0, 5])
        XCTAssertTrue(heights.isCovered(at: 100))
        XCTAssertFalse(heights.isCovered(at: 60))
    }

    func testTheRouteCrossesABridgeOverAStreet() {
        // La route monte à 5 m puis passe au-dessus d'une rue au sol.
        let surfaces = RoadSurfaces(surfaces: [strip(from: -10, to: 210, curve: 1), strip(from: 90, to: 110, curve: nil)],
                                    curves: [1: curve([(0, 0), (60, 5), (200, 5)])])
        var heights = RouteHeights()
        heights.update(from: 0, to: 200, path: path, surfaces: surfaces)
        XCTAssertEqual(heights.height(at: 32), 32.0 / 12, accuracy: 0.05)
        XCTAssertFalse(heights.isCovered(at: 100))
        for d in stride(from: 64.0, through: 196, by: 4) { XCTAssertEqual(heights.height(at: d), 5, accuracy: 0.05, "à \(d) m") }
    }

    func testGapsInTheMapAreFilled() {
        let surfaces = RoadSurfaces(surfaces: [strip(from: -10, to: 80, curve: 1), strip(from: 120, to: 210, curve: 1)],
                                    curves: [1: .init(fixedHeight: 5)])
        var heights = RouteHeights()
        heights.update(from: 0, to: 200, path: path, surfaces: surfaces)
        XCTAssertEqual(heights.height(at: 100), 5, accuracy: 1e-9)
    }

    func testNoRoadDataMeansGroundLevel() {
        var heights = RouteHeights()
        heights.update(from: 0, to: 200, path: path, surfaces: RoadSurfaces())
        XCTAssertEqual(heights.height(at: 50), 0)
        XCTAssertEqual(heights.profile(from: 0, to: 200).map(\.height), [0, 0])
    }

    func testProfileStaysCloseToTheHeights() {
        let surfaces = RoadSurfaces(surfaces: [strip(from: -10, to: 210, curve: 1)],
                                    curves: [1: curve([(0, 0), (60, 5), (120, 5), (200, -3)])])
        var heights = RouteHeights()
        heights.update(from: 0, to: 200, path: path, surfaces: surfaces)
        let profile = heights.profile(from: 0, to: 200)
        XCTAssertLessThan(profile.count, 12)
        for (a, b) in zip(profile, profile.dropFirst()) {
            XCTAssertLessThan(a.distance, b.distance)
            for d in stride(from: a.distance, to: b.distance, by: 2) {
                let drawn = a.height + (b.height - a.height) * (d - a.distance) / (b.distance - a.distance)
                XCTAssertEqual(drawn, heights.height(at: d), accuracy: 0.35, "à \(d) m")
            }
        }
    }
}
