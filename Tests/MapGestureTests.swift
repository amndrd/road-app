import CoreLocation
import XCTest
@testable import RoadApp

final class MapGestureTests: XCTestCase {
    private let frame = 1.0 / 60

    private func finger(_ id: Int, _ x: Double, _ y: Double) -> MapGesture.Finger { .init(id: id, position: .init(x: x, y: y)) }

    func testADragNeverJumpsAndGlidesToAStop() throws {
        var gesture = MapGesture()
        gesture.touch([finger(1, 100, 400)], tapCount: 1)
        var last: CGPoint?
        for i in 1...20 {
            guard let step = gesture.advance(to: [finger(1, 100 + Double(i) * 5, 400)], by: frame) else { continue }
            XCTAssertLessThanOrEqual(step.to.x - step.from.x, 5.001)
            if let last { XCTAssertEqual(step.from, last) }
            last = step.to
        }
        gesture.lift([])
        var previous = 5.2, count = 0
        while gesture.isActive {
            let step = try XCTUnwrap(gesture.advance(to: [], by: frame))
            XCTAssertEqual(step.from.x, try XCTUnwrap(last).x, accuracy: 0.001)
            XCTAssertLessThan(step.to.x - step.from.x, previous)
            previous = step.to.x - step.from.x
            count += 1
            XCTAssertLessThan(count, 300)
        }
        XCTAssertGreaterThan(count, 30)
    }

    func testHoldingStillBeforeLiftingLeavesNoGlide() {
        var gesture = MapGesture()
        gesture.touch([finger(1, 100, 400)], tapCount: 1)
        for i in 1...10 { _ = gesture.advance(to: [finger(1, 100 + Double(i) * 8, 400)], by: frame) }
        for _ in 1...15 { _ = gesture.advance(to: [finger(1, 180, 400)], by: frame) }
        gesture.lift([])
        XCTAssertFalse(gesture.isActive)
    }

    func testAddingOrLiftingAFingerDoesNotMoveTheMap() {
        var gesture = MapGesture()
        gesture.touch([finger(1, 100, 400)], tapCount: 1)
        for i in 1...10 { _ = gesture.advance(to: [finger(1, 100 + Double(i) * 8, 400)], by: frame) }
        gesture.touch([finger(1, 180, 400), finger(2, 300, 600)], tapCount: 1)
        XCTAssertNil(gesture.advance(to: [finger(1, 180, 400), finger(2, 300, 600)], by: frame))
        gesture.lift([finger(2, 300, 600)])
        XCTAssertNil(gesture.advance(to: [finger(2, 300, 600)], by: frame))
    }

    func testPinchingZoomsWithoutTurning() {
        var gesture = MapGesture()
        gesture.touch([finger(1, 150, 400), finger(2, 250, 400)], tapCount: 1)
        var zoom = 0.0, rotation = 0.0
        for i in 1...30 {
            let step = gesture.advance(to: [finger(1, 150 - Double(i) * 3, 400), finger(2, 250 + Double(i) * 3, 402)], by: frame)
            zoom += step?.zoom ?? 0
            rotation += step?.rotation ?? 0
        }
        XCTAssertEqual(zoom, log2(2.8), accuracy: 0.15)
        XCTAssertEqual(rotation, 0)
    }

    func testTwoFingersSlidingTogetherTiltTheMap() {
        var gesture = MapGesture()
        gesture.touch([finger(1, 150, 600), finger(2, 260, 600)], tapCount: 1)
        var tilt = 0.0
        for i in 1...30 {
            let y = 600 - Double(i) * 4
            tilt += gesture.advance(to: [finger(1, 150, y), finger(2, 260, y)], by: frame)?.tilt ?? 0
        }
        XCTAssertEqual(tilt, 35, accuracy: 5)
    }

    func testDoubleTapZoomsInSmoothly() {
        var gesture = MapGesture()
        gesture.touch([finger(1, 100, 100)], tapCount: 2)
        _ = gesture.advance(to: [finger(1, 100, 100)], by: frame)
        gesture.lift([])
        var zoom = 0.0
        while let step = gesture.advance(to: [], by: frame) {
            XCTAssertLessThan(step.zoom, 0.25)
            zoom += step.zoom
        }
        XCTAssertEqual(zoom, 1, accuracy: 0.001)
    }

    func testReturningToTheCarIsSmoothFromFarAway() {
        let car = CLLocationCoordinate2D(latitude: 47.6, longitude: -122.3)
        let away = CameraRig.View(center: .init(latitude: 47.63, longitude: -122.33), zoom: 18, bearing: 200, pitch: 60)
        var rig = CameraRig()
        rig.isFollowing = false
        rig.recenter(from: away, to: car)
        var last = away
        while rig.isMoving {
            rig.advance(by: frame)
            let view = rig.view(behind: car, bearing: 10)
            // Déplacement à l'écran entre deux images, en points.
            let metres = hypot((view.center.latitude - last.center.latitude) * 111_320, (view.center.longitude - last.center.longitude) * 75_000)
            let points = metres / (40_075_016 * cos(47.6 * .pi / 180) / 512 / pow(2, min(view.zoom, last.zoom)))
            XCTAssertLessThan(points, 150)
            XCTAssertLessThan(abs(view.zoom - last.zoom), 0.2)
            last = view
        }
        XCTAssertEqual(last.center.latitude, car.latitude)
        XCTAssertEqual(last.zoom, CameraRig.driveZoom)
    }

    // MARK: Vue de loin

    /// On recule jusqu'au pays, à plat, sans dépasser la limite ni garder de recul « en trop ».
    func testZoomingOutReachesTheCountryAndStops() {
        let car = CLLocationCoordinate2D(latitude: 50.85, longitude: 4.35)
        for is3D in [true, false] {
            var rig = CameraRig()
            (rig.is3D, rig.blend) = (is3D, is3D ? 1 : 0)
            for _ in 0..<40 { rig.adjust(by: .init(kind: .pinch, from: .zero, to: .zero, zoom: -0.5)) }
            let far = rig.view(behind: car, bearing: 0)
            XCTAssertEqual(far.zoom, CameraRig.zoomLimits.lowerBound, accuracy: 1e-6)
            XCTAssertEqual(far.pitch, 0, accuracy: 1e-6)
            XCTAssertTrue(rig.isFar)
            rig.adjust(by: .init(kind: .pinch, from: .zero, to: .zero, zoom: 1))
            XCTAssertEqual(rig.view(behind: car, bearing: 0).zoom, CameraRig.zoomLimits.lowerBound + 1, accuracy: 1e-6)
        }
    }

    /// Le retour vers la voiture ne saute jamais, même depuis un autre pays.
    func testComingBackFromFarAwayIsSmooth() {
        let car = CLLocationCoordinate2D(latitude: 50.85, longitude: 4.35)
        for (place, zoom) in [(CLLocationCoordinate2D(latitude: 48.86, longitude: 2.35), 5.0), (.init(latitude: 40.71, longitude: -74), 16), (car, 4.4)] {
            var rig = CameraRig()
            rig.recenter(from: .init(center: place, zoom: zoom, bearing: 0, pitch: 0), to: car)
            var last = rig.view(behind: car, bearing: 0), frames = 0
            while rig.isMoving {
                rig.advance(by: 1.0 / 60)
                let now = rig.view(behind: car, bearing: 0)
                XCTAssertGreaterThanOrEqual(now.zoom, 1)
                XCTAssertLessThan(abs(now.zoom - last.zoom), 0.4)
                (last, frames) = (now, frames + 1)
            }
            XCTAssertEqual(last.zoom, CameraRig.driveZoom, accuracy: 1e-6)
            XCTAssertLessThan(frames, 60 * 5)
        }
    }
}
