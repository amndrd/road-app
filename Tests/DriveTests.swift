import CoreLocation
import XCTest
@testable import RoadApp

final class DriveTests: XCTestCase {
    private func loadPath(_ route: DemoRoute = .mountain) throws -> RoutePath {
        try XCTUnwrap(RoutePath.load(named: route.rawValue))
    }

    func testRouteLoads() throws {
        XCTAssertEqual(try loadPath().length, 27_700, accuracy: 400)
    }

    func testShortestAngleCrossesNorth() {
        XCTAssertEqual(Angle.delta(from: 350, to: 10), 20, accuracy: 1e-9)
        XCTAssertEqual(Angle.delta(from: 10, to: 350), -20, accuracy: 1e-9)
    }

    func testRejectsUnusableRoutes() {
        let p = CLLocationCoordinate2D(latitude: 48, longitude: 7)
        XCTAssertNil(RoutePath(coordinates: []))
        XCTAssertNil(RoutePath(coordinates: [p, p]))
    }

    /// Trajet complet à 60 images/s : ni saut, ni recul, ni sortie de route, ni rotation brusque.
    func testMountainDriveIsSmooth() throws { try checkWholeDrive(.mountain) }
    func testCityDriveIsSmooth() throws { try checkWholeDrive(.brussels) }

    private func checkWholeDrive(_ route: DemoRoute) throws {
        let path = try loadPath(route)
        let drive = SimulatedDrive(path: path, cruise: route.cruise)
        var engine = DriveEngine(drive: drive)
        let dt = 1.0 / 60
        var previous = engine.frame
        var clock = 0.0
        var maxStep = 0.0, maxTurn = 0.0, maxCameraTurn = 0.0, maxOffRoute = 0.0, maxBackward = 0.0, maxProgressGap = 0.0
        while !engine.isFinished {
            engine.advance(by: dt)
            clock += dt
            let f = engine.frame
            let move = path.plane.point(f.car.coordinate) - path.plane.point(previous.car.coordinate)
            maxStep = max(maxStep, move.length)
            let dir = PlanePoint.direction(bearing: f.car.bearing)
            maxBackward = max(maxBackward, -(move.x * dir.x + move.y * dir.y))
            maxTurn = max(maxTurn, abs(Angle.delta(from: previous.car.bearing, to: f.car.bearing)))
            maxCameraTurn = max(maxCameraTurn, abs(Angle.delta(from: previous.cameraBearing, to: f.cameraBearing)))
            let truth = path.plane.point(drive.fix(at: clock - 1).coordinate)
            maxOffRoute = max(maxOffRoute, (path.plane.point(f.car.coordinate) - truth).length)
            maxProgressGap = max(maxProgressGap, abs(f.distance - drive.path.distance(nearest: truth, from: max(f.distance - 3, 0), window: 6)))
            previous = f
        }
        print("MESURES durée=\(drive.duration) pas=\(maxStep) recul=\(maxBackward) rotation=\(maxTurn) caméra=\(maxCameraTurn) écart=\(maxOffRoute)")
        XCTAssertLessThan(maxStep, 0.3)
        XCTAssertLessThan(maxBackward, 0.001)
        XCTAssertLessThan(maxTurn, 1.5)
        XCTAssertLessThan(maxCameraTurn, 1)
        XCTAssertLessThan(maxOffRoute, 0.5)
        XCTAssertLessThan(maxProgressGap, 1)
        XCTAssertEqual(engine.frame.distance, path.length, accuracy: 0.5)
        let end = path.plane.point(engine.frame.car.coordinate) - path.point(at: path.length)
        XCTAssertLessThan(end.length, 0.1)
    }

    func testDirectionsFollowTheRoute() throws {
        let path = try loadPath(.brussels)
        XCTAssertEqual(path.steps.map(\.distance), path.steps.map(\.distance).sorted())
        let start = DriveInfo(steps: path.steps, distance: 10, length: path.length)
        XCTAssertEqual(start.street, "Rue Ducale")
        XCTAssertEqual(start.nextTurn, .right)
        XCTAssertEqual(start.nextStreet, "Place des Palais")
        let end = DriveInfo(steps: path.steps, distance: path.length - 30, length: path.length)
        XCTAssertEqual(end.nextTurn, .arrival)
        XCTAssertEqual(end.metersToTurn, 30)
    }

    func testDaylightInBrussels() throws {
        let brussels = CLLocationCoordinate2D(latitude: 50.85, longitude: 4.35)
        func date(_ s: String) throws -> Date { try XCTUnwrap(ISO8601DateFormatter().date(from: s)) }
        // Solstices à midi solaire : 90 - latitude ± 23,44.
        XCTAssertEqual(Daylight.sunElevation(at: brussels, date: try date("2026-06-21T11:44:00Z")), 62.6, accuracy: 0.3)
        XCTAssertEqual(Daylight.sunElevation(at: brussels, date: try date("2026-12-21T11:41:00Z")), 15.7, accuracy: 0.3)
        XCTAssertTrue(Daylight.isDay(at: brussels, date: try date("2026-06-21T19:30:00Z")))
        XCTAssertFalse(Daylight.isDay(at: brussels, date: try date("2026-12-29T17:30:00Z")))
    }
}
