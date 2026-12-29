import CoreLocation
import XCTest
@testable import RoadApp

final class DriveTests: XCTestCase {
    private func loadPath(_ route: DemoRoute) throws -> RoutePath {
        try XCTUnwrap(RoutePath.load(named: route.rawValue))
    }

    func testAllRoutesLoad() throws {
        for route in DemoRoute.allCases {
            let path = try loadPath(route)
            XCTAssertGreaterThan(path.length, 1_500, route.rawValue)
            XCTAssertEqual(path.steps.last?.turn, .arrival, route.rawValue)
            XCTAssertEqual(path.steps.map(\.distance), path.steps.map(\.distance).sorted(), route.rawValue)
        }
    }

    /// En France, signaler la position exacte d'un radar est interdit.
    func testNoSpeedCameraIsShownInFrance() throws {
        XCTAssertTrue(try loadPath(.paris).cameras.isEmpty)
        XCTAssertTrue(try loadPath(.mountain).cameras.isEmpty)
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

    /// Chaque trajet complet à 60 images/s : ni saut, ni recul, ni sortie de route, ni rotation brusque.
    func testEveryDriveIsSmooth() throws {
        for route in DemoRoute.allCases { try checkWholeDrive(route) }
    }

    private func checkWholeDrive(_ route: DemoRoute) throws {
        let path = try loadPath(route)
        let drive = SimulatedDrive(path: path)
        var engine = DriveEngine(drive: drive)
        let dt = 1.0 / 60
        let topSpeed = path.steps.map(\.cruise).max() ?? 0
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
        print("MESURES \(route.rawValue) durée=\(Int(drive.duration)) pas=\(maxStep) recul=\(maxBackward) rotation=\(maxTurn) caméra=\(maxCameraTurn) écart=\(maxOffRoute)")
        XCTAssertLessThan(maxStep, topSpeed / 60 * 1.1, route.rawValue)
        XCTAssertLessThan(maxBackward, 0.001, route.rawValue)
        XCTAssertLessThan(maxTurn, 1.5, route.rawValue)
        XCTAssertLessThan(maxCameraTurn, 1, route.rawValue)
        XCTAssertLessThan(maxOffRoute, 0.5, route.rawValue)
        XCTAssertLessThan(maxProgressGap, 1, route.rawValue)
        XCTAssertEqual(engine.frame.distance, path.length, accuracy: 0.5, route.rawValue)
    }

    func testTurnArrowsStayOnTheRoute() throws {
        for route in DemoRoute.allCases {
            let path = try loadPath(route)
            for arrow in path.steps.compactMap({ TurnArrow(step: $0, path: path) }) {
                XCTAssertEqual(arrow.outline.first?.latitude, arrow.outline.last?.latitude)
                for c in arrow.outline {
                    let p = path.plane.point(c)
                    let nearest = path.point(at: path.distance(nearest: p, from: max(arrow.start - 5, 0)))
                    XCTAssertLessThan((p - nearest).length, 4.6, route.rawValue)
                }
            }
        }
    }

    func testSwitchingBetweenFlatAnd3D() {
        let car = CLLocationCoordinate2D(latitude: 47.6, longitude: -122.3)
        var rig = CameraRig()
        XCTAssertEqual(rig.view(behind: car, bearing: 0).pitch, CameraRig.drivePitch)
        rig.is3D = false
        XCTAssertTrue(rig.isMoving)
        var pitch = CameraRig.drivePitch
        while rig.isMoving {
            rig.advance(by: 1.0 / 60)
            let next = rig.view(behind: car, bearing: 0).pitch
            XCTAssertLessThanOrEqual(next, pitch)
            pitch = next
        }
        XCTAssertEqual(pitch, 0)
        XCTAssertEqual(rig.buildingRise, 0)
        XCTAssertEqual(rig.carPresence, 0)
    }

    func testRecenteringStartsFromTheCurrentView() {
        let car = CLLocationCoordinate2D(latitude: 47.6, longitude: -122.3)
        let away = CameraRig.View(center: .init(latitude: 47.7, longitude: -122.4), zoom: 14, bearing: 350, pitch: 20)
        var rig = CameraRig()
        rig.isFollowing = false
        rig.recenter(from: away, to: car)
        XCTAssertEqual(rig.view(behind: car, bearing: 10), away)
        while rig.isMoving { rig.advance(by: 1.0 / 60) }
        XCTAssertEqual(rig.view(behind: car, bearing: 10).center.latitude, car.latitude)
        XCTAssertTrue(rig.isFollowing)
    }
}
