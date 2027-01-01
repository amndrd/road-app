import CoreLocation
import XCTest
@testable import RoadApp

final class LiveDriveTests: XCTestCase {
    private let home = CLLocationCoordinate2D(latitude: 50.84, longitude: 4.36)

    /// Bruit reproductible d'un essai à l'autre.
    private struct Noise {
        var seed: UInt64 = 7
        mutating func next(_ size: Double) -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return (Double(seed >> 33) / Double(UInt64(1) << 31) * 2 - 1) * size
        }
    }

    private struct Ride {
        var drive: LiveDrive
        var longestStep = 0.0, longestBackward = 0.0, sharpestTurn = 0.0
        var offRoad: [Double] = []
    }

    private func reading(_ plane: LocalPlane, _ x: Double, _ y: Double, at time: Double, accuracy: Double = 5,
                         course: Double? = 90, speed: Double? = 10) -> GPSReading {
        .init(time: time, coordinate: plane.coordinate(.init(x: x, y: y)), accuracy: accuracy, course: course, speed: speed)
    }

    /// Rejoue un trajet réel avec un GPS imprécis, à 60 images par seconde.
    private func ride(_ route: DemoRoute, noise size: Double, seconds: Int, gyroscope: Bool, lost: Range<Int> = 0..<0) throws -> Ride {
        let path = try XCTUnwrap(RoutePath.load(named: route.rawValue)), truth = SimulatedDrive(path: path)
        var noise = Noise()
        func measure(_ second: Int) -> GPSReading {
            let fix = truth.fix(at: Double(second)), p = path.plane.point(fix.coordinate)
            return .init(time: fix.time, coordinate: path.plane.coordinate(.init(x: p.x + noise.next(size), y: p.y + noise.next(size))),
                         accuracy: 8, course: fix.speed > 1 ? Angle.normalized(fix.course + noise.next(5)) : nil, speed: fix.speed)
        }
        var ride = Ride(drive: LiveDrive(start: measure(0)))
        ride.drive.roads.roads = [.init(name: "Rue", isOneWay: false, isMinor: false, points: path.coordinates.map(ride.drive.plane.point))]
        var next = 1, previous = ride.drive.frame
        for image in 0..<(seconds * 60) {
            let now = Double(image) / 60
            // L'iPhone livre chaque mesure avec un petit retard.
            if now >= Double(next) + 0.2 {
                if !lost.contains(next) { ride.drive.receive(measure(next)) }
                next += 1
            }
            if gyroscope {
                ride.drive.turn(rate: Angle.delta(from: truth.fix(at: now - 0.05).course, to: truth.fix(at: now + 0.05).course) / 0.1)
            }
            ride.drive.advance(to: now)
            let frame = ride.drive.frame, here = path.plane.point(frame.car.coordinate)
            let move = here - path.plane.point(previous.car.coordinate), ahead = PlanePoint.direction(bearing: frame.car.bearing)
            if now > 5 {
                ride.longestStep = max(ride.longestStep, move.length)
                ride.longestBackward = max(ride.longestBackward, -(move.x * ahead.x + move.y * ahead.y))
                ride.sharpestTurn = max(ride.sharpestTurn, abs(Angle.delta(from: previous.car.bearing, to: frame.car.bearing)))
                let near = path.point(at: path.distance(nearest: here, from: 0, window: path.length))
                ride.offRoad.append((near - here).length)
            }
            previous = frame
        }
        return ride
    }

    func testANoisySignalStillGivesASmoothDriveOnTheRoad() throws {
        for route in [DemoRoute.seattle, .brussels, .paris] {
            for gyroscope in [true, false] {
                let ride = try ride(route, noise: 5, seconds: 120, gyroscope: gyroscope), name = "\(route.rawValue) \(gyroscope)"
                print("GPS \(name) pas=\(ride.longestStep) recul=\(ride.longestBackward) rotation=\(ride.sharpestTurn) écart=\(ride.offRoad.max() ?? 0)")
                XCTAssertLessThan(ride.longestStep, 1, name)
                XCTAssertLessThan(ride.longestBackward, 0.05, name)
                XCTAssertLessThan(ride.sharpestTurn, 3, name)
                // Dans les virages, la voiture quitte le trait de la rue pour suivre sa vraie courbe.
                XCTAssertLessThan(ride.offRoad.max() ?? 99, 7, name)
            }
        }
    }

    func testACarAtARedLightDoesNotMove() {
        let plane = LocalPlane(origin: home)
        var drive = LiveDrive(start: reading(plane, 0, 0, at: 0)), noise = Noise()
        var place: PlanePoint?
        for second in 1...40 {
            // Arrêt après cinq secondes ; le GPS continue de flotter.
            let isMoving = second <= 5, x = min(Double(second), 5) * 10
            drive.receive(reading(plane, x + (isMoving ? 0 : noise.next(6)), isMoving ? 0 : noise.next(6), at: Double(second),
                                  course: isMoving ? 90 : nil, speed: isMoving ? 10 : 0.3))
            for image in 0..<60 { drive.advance(to: Double(second) + Double(image) / 60) }
            let now = plane.point(drive.frame.car.coordinate)
            if let place, second > 10 { XCTAssertEqual((now - place).length, 0, accuracy: 0.01) }
            if second >= 10 { place = now }
        }
        XCTAssertEqual(drive.frame.car.bearing, 90, accuracy: 1)
        XCTAssertTrue(drive.isSettled)
    }

    /// Certains GPS ne donnent pas la direction : on la déduit du déplacement, sinon la voiture roulerait en marche arrière.
    func testTheDirectionComesFromTheMovementWhenTheGPSGivesNone() {
        let plane = LocalPlane(origin: home)
        for direction in [90.0, 270] {
            var drive = LiveDrive(start: reading(plane, 0, 0, at: 0, course: nil))
            drive.roads.roads = [road("Rue", (-500, 0), (500, 0))]
            for second in 1...8 {
                let way = PlanePoint.direction(bearing: direction) * (Double(second) * 9)
                drive.receive(reading(plane, way.x, 2, at: Double(second), course: nil, speed: 9))
                for image in 0..<60 { drive.advance(to: Double(second) + Double(image) / 60) }
            }
            XCTAssertEqual(drive.frame.car.bearing, direction, accuracy: 1)
        }
    }

    /// Dans un tunnel, la voiture ralentit et s'arrête sans partir au loin.
    func testLosingTheSignalSlowsTheCarDown() {
        let plane = LocalPlane(origin: home)
        var drive = LiveDrive(start: reading(plane, 0, 0, at: 0))
        for second in 1...10 {
            drive.receive(reading(plane, Double(second) * 10, 0, at: Double(second)))
            for image in 0..<60 { drive.advance(to: Double(second) + Double(image) / 60) }
        }
        var last = 0.0, steps: [Double] = []
        for image in 0..<900 {
            drive.advance(to: 11 + Double(image) / 60)
            let x = plane.point(drive.frame.car.coordinate).x
            steps.append(x - last)
            last = x
        }
        XCTAssertLessThan(last, 130)
        XCTAssertGreaterThan(last, 105)
        XCTAssertGreaterThanOrEqual(steps.dropFirst().min() ?? -1, -0.001)
        XCTAssertEqual(steps.last ?? 1, 0, accuracy: 1e-6)
        // Le signal revient 400 m plus loin : la voiture y réapparaît, sans traverser la ville.
        drive.receive(reading(plane, 500, 0, at: 40))
        drive.advance(to: 42)
        XCTAssertEqual(plane.point(drive.frame.car.coordinate).x, 500, accuracy: 1)
    }

    func testWrongMeasuresAreIgnored() {
        let plane = LocalPlane(origin: home)
        var drive = LiveDrive(start: reading(plane, 0, 0, at: 0)), clock = 0.0
        func wait(until time: Double) { while clock < time { drive.advance(to: clock); clock += 1.0 / 60 } }
        for second in 1...3 {
            wait(until: Double(second))
            drive.receive(reading(plane, Double(second) * 10, 0, at: Double(second)))
        }
        drive.receive(reading(plane, 900, 900, at: 3.2))
        drive.receive(reading(plane, 400, 0, at: 3.4, accuracy: 200))
        wait(until: 4)
        drive.receive(reading(plane, 40, 0, at: 4))
        wait(until: 5)
        XCTAssertEqual(plane.point(drive.frame.car.coordinate).x, 50, accuracy: 4)
        XCTAssertEqual(plane.point(drive.frame.car.coordinate).y, 0, accuracy: 0.5)
    }

    // MARK: Virages

    /// Virage à droite à un carrefour où l'ancienne rue continue tout droit, avec un GPS en retard comme le vrai.
    /// Renvoie de combien de secondes la voiture affichée tourne après la vraie, et son plus grand écart avec elle.
    private func rightTurn(phoneInHand: Bool = false) -> (delay: Double, gap: Double, drive: LiveDrive) {
        let plane = LocalPlane(origin: home), speed = 6.0, radius = 9.0, arc = radius * .pi / 2
        // Vers le nord jusqu'au carrefour (0, 0), puis vers l'est.
        func truth(_ time: Double) -> (p: PlanePoint, bearing: Double) {
            let d = max(time, 0) * speed - 90
            if d < 0 { return (.init(x: 0, y: d - radius), 0) }
            if d > arc { return (.init(x: radius + d - arc, y: 0), 90) }
            let angle = d / radius
            return (.init(x: radius * (1 - cos(angle)), y: radius * (sin(angle) - 1)), angle * 180 / .pi)
        }
        var noise = Noise()
        func measure(_ second: Int) -> GPSReading {
            let time = Double(second), p = truth(time).p
            return reading(plane, p.x + noise.next(2), p.y + noise.next(2), at: time, course: truth(time - 0.6).bearing, speed: speed)
        }
        var drive = LiveDrive(start: measure(0)), next = 1, delay = -1.0, gap = 0.0
        drive.roads.roads = [road("Nord", (0, -200), (0, 200)), road("Est", (-200, 0), (200, 0))].map { street in
            var street = street
            street.points = street.points.map { drive.plane.point(plane.coordinate($0)) }
            return street
        }
        for image in 0..<(30 * 60) {
            let now = Double(image) / 60
            if now >= Double(next) + 0.25 { drive.receive(measure(next)); next += 1 }
            let hand = phoneInHand && Int(now) % 7 == 3 ? 80 * sin(now * 9) : 0
            drive.turn(rate: Angle.delta(from: truth(now - 0.05).bearing, to: truth(now + 0.05).bearing) / 0.1 + hand)
            drive.advance(to: now)
            if delay < 0, drive.frame.car.bearing > 45, drive.frame.car.bearing < 180 { delay = now - (90 + arc / 2) / speed }
            if now > 5 { gap = max(gap, (plane.point(drive.frame.car.coordinate) - truth(now).p).length) }
        }
        return (delay, gap, drive)
    }

    func testTheCarTurnsWhenTheRealOneDoes() {
        let turn = rightTurn()
        XCTAssertEqual(turn.delay, 0, accuracy: 0.5)
        XCTAssertLessThan(turn.gap, 6)
        XCTAssertEqual(turn.drive.frame.car.bearing, 90, accuracy: 2)
        XCTAssertEqual(turn.drive.frame.street, "Est")
    }

    func testMovingThePhoneInHandDoesNotLoseTheCar() {
        let turn = rightTurn(phoneInHand: true)
        XCTAssertLessThan(turn.gap, 12)
        XCTAssertEqual(turn.drive.frame.car.bearing, 90, accuracy: 5)
        XCTAssertEqual(turn.drive.frame.street, "Est")
    }

    func testTurningThePhoneAtARedLightDoesNotTurnTheCar() {
        let plane = LocalPlane(origin: home)
        var drive = LiveDrive(start: reading(plane, 0, 0, at: 0, speed: 0))
        for image in 0..<600 {
            if image % 60 == 0, image > 0 { drive.receive(reading(plane, 0, 0, at: Double(image) / 60, course: nil, speed: 0)) }
            drive.turn(rate: 50)
            drive.advance(to: Double(image) / 60)
        }
        XCTAssertEqual(drive.frame.car.bearing, 90, accuracy: 0.01)
    }

    // MARK: Garée

    private struct Walk { var drive: LiveDrive, clock: Double, seed = Noise() }

    /// Se déplace à `speed` vers `bearing` pendant `seconds`, avec un GPS qui flotte de `drift` mètres.
    private func go(_ walk: inout Walk, from p: inout PlanePoint, bearing: Double, speed: Double, seconds: Int, accuracy: Double = 5,
                    drift: Double = 2, activity: LiveDrive.Activity? = nil) {
        let plane = LocalPlane(origin: home)
        for _ in 0..<seconds {
            walk.clock += 1
            p = p + PlanePoint.direction(bearing: bearing) * speed
            walk.drive.sense(activity)
            walk.drive.receive(reading(plane, p.x + walk.seed.next(drift), p.y + walk.seed.next(drift), at: walk.clock, accuracy: accuracy,
                                       course: speed > 1 ? bearing : nil, speed: max(speed + walk.seed.next(0.3), 0)))
            for image in 0..<60 { walk.drive.turn(rate: speed < 3 ? walk.seed.next(80) : 0); walk.drive.advance(to: walk.clock + Double(image) / 60) }
        }
    }

    private func parkedOnTheStreet() -> (Walk, PlanePoint) {
        let plane = LocalPlane(origin: home)
        var walk = Walk(drive: LiveDrive(start: reading(plane, 0, 0, at: 0, speed: 0)), clock: 0), p = PlanePoint(x: 0, y: 0)
        walk.drive.roads.roads = [road("Rue", (-900, 0), (900, 0))]
        go(&walk, from: &p, bearing: 90, speed: 10, seconds: 15)
        go(&walk, from: &p, bearing: 90, speed: 0, seconds: 10)
        return (walk, p)
    }

    /// On descend, on entre chez soi, on marche dans la maison : la voiture ne bouge plus, même sans savoir qu'on marche.
    func testTheCarStaysParkedWhileWeWalkAway() {
        for activity in [LiveDrive.Activity.onFoot, nil] {
            var (walk, p) = parkedOnTheStreet()
            let before = walk.drive.frame.car, spot = walk.drive.plane.point(before.coordinate)
            XCTAssertEqual(spot.y, -1.5, accuracy: 1)
            go(&walk, from: &p, bearing: 0, speed: 1.5, seconds: 120, activity: activity)
            go(&walk, from: &p, bearing: 200, speed: 0.4, seconds: 60, accuracy: 25, drift: 15)
            XCTAssertEqual((walk.drive.plane.point(walk.drive.frame.car.coordinate) - spot).length, 0, accuracy: 0.01)
            XCTAssertEqual(walk.drive.frame.car.bearing, before.bearing, accuracy: 0.01)
            XCTAssertTrue(walk.drive.isParked)
        }
    }

    /// L'app s'ouvre à la maison : la voiture attend dans la rue, droite, quoi que fasse le GPS.
    func testOpeningTheAppAtHomeDoesNotMoveTheCar() {
        let plane = LocalPlane(origin: home)
        var walk = Walk(drive: LiveDrive(start: reading(plane, 0, 12, at: 0, accuracy: 12, course: nil, speed: 0)), clock: 0), p = PlanePoint(x: 0, y: 12)
        walk.drive.roads.roads = [.init(name: "Rue", isOneWay: true, isMinor: false, points: [.init(x: -900, y: -12), .init(x: 900, y: -12)])]
        go(&walk, from: &p, bearing: 0, speed: 1.6, seconds: 20, accuracy: 15, drift: 8)
        go(&walk, from: &p, bearing: 180, speed: 1.6, seconds: 20, accuracy: 15, drift: 8)
        XCTAssertEqual(walk.drive.plane.point(walk.drive.frame.car.coordinate).y, -12, accuracy: 0.5)
        XCTAssertEqual(walk.drive.frame.car.bearing, 90, accuracy: 0.5)
    }

    /// La première position tombe une rue à côté : on attend, puis la voiture est posée d'un coup, nom et caméra compris.
    func testTheMapWaitsForTheRightStreet() {
        let plane = LocalPlane(origin: home)
        var drive = LiveDrive(start: reading(plane, 0, 0, at: 0, accuracy: 45, course: nil, speed: 0)), clock = 0.0
        drive.roads.roads = [road("Autre", (-900, 5), (900, 5)), road("Rue", (80, -900), (80, 900))]
        func wait(_ seconds: Double) { for _ in 0..<Int(seconds * 60) { clock += 1.0 / 60; drive.advance(to: clock) } }
        wait(1)
        XCTAssertEqual(drive.frame.street, "Autre")
        XCTAssertFalse(drive.isFound)
        drive.receive(reading(plane, 75, 100, at: clock, accuracy: 12, course: nil, speed: 0))
        wait(0.1)
        XCTAssertTrue(drive.isFound)
        XCTAssertEqual(drive.frame.street, "Rue")
        XCTAssertEqual(Angle.delta(from: drive.frame.cameraBearing, to: drive.frame.car.bearing), 0, accuracy: 0.01)
    }

    /// Au fond d'un bâtiment, le GPS ne se précise jamais ; en roulant, le conducteur a besoin de la carte tout de suite.
    func testTheMapNeverWaitsForLong() {
        let plane = LocalPlane(origin: home)
        for (speed, time) in [(0.0, 3.2), (12, 2.1)] {
            var drive = LiveDrive(start: reading(plane, 0, 0, at: 0, accuracy: speed > 0 ? 20 : 45, course: 90, speed: speed))
            drive.roads.roads = [road("Rue", (-900, 0), (900, 0))]
            for image in 0...Int(time * 60) {
                if speed > 0, image > 0, image % 60 == 0 {
                    let now = Double(image) / 60
                    drive.receive(reading(plane, speed * now, 0, at: now, accuracy: 20, course: 90, speed: speed))
                }
                drive.advance(to: Double(image) / 60)
            }
            XCTAssertTrue(drive.isFound)
            XCTAssertEqual(drive.isOnTheMove, speed > 0)
        }
    }

    /// Chez soi, la position se corrige par bonds, sans allure ou avec une allure inventée : ce n'est pas un départ.
    /// La voiture reste garée dans la rue, et la carte attend la ville.
    func testAPositionFindingItselfIsNotADeparture() {
        let plane = LocalPlane(origin: home)
        for (speed, course) in [(nil, nil), (5.0, nil), (5, 200)] as [(Double?, Double?)] {
            // La première mesure date de quelques secondes.
            var drive = LiveDrive(start: reading(plane, 0, 0, at: -8, accuracy: 12, course: course, speed: speed)), clock = 0.0
            drive.roads.roads = [road("Rue", (-900, -30), (900, -30))]
            drive.advance(to: 0)
            XCTAssertFalse(drive.isFound)
            for (x, y) in [(18.0, 4.0), (30, 12), (38, 20), (43, 14)] {
                clock += 1
                drive.receive(reading(plane, x, y, at: clock, accuracy: 18, course: course, speed: speed))
                for image in 0..<60 { drive.advance(to: clock + Double(image) / 60) }
                XCTAssertFalse(drive.isOnTheMove)
            }
            XCTAssertEqual(plane.point(drive.frame.car.coordinate).y, -30, accuracy: 2)
        }
    }

    /// Un bâtiment profond, à 90 m de la rue, alors qu'on marche en travers : la voiture est quand même dans la rue, dans le bon sens.
    func testOpeningDeepInsideABuildingPutsTheCarOnTheStreet() {
        let plane = LocalPlane(origin: home)
        var drive = LiveDrive(start: reading(plane, 0, 0, at: 0, accuracy: 5, course: 0, speed: 1.2))
        drive.roads.roads = [.init(name: "Rue", isOneWay: true, isMinor: false, points: [.init(x: 900, y: -90), .init(x: -900, y: -90)])]
        for image in 0..<60 { drive.advance(to: Double(image) / 60) }
        XCTAssertEqual(plane.point(drive.frame.car.coordinate).y, -90, accuracy: 0.1)
        XCTAssertEqual(drive.frame.car.bearing, 270, accuracy: 0.1)
    }

    /// La carte donne d'abord un tracé grossier, puis le vrai ; et un passage privé sous un immeuble n'est pas une rue.
    func testAWaitingCarFollowsBetterRoadData() {
        let plane = LocalPlane(origin: home)
        var drive = LiveDrive(start: reading(plane, 0, 0, at: 0, course: nil, speed: 0)), clock = 0.0
        func wait() { for _ in 0..<60 { clock += 1.0 / 60; drive.advance(to: clock) } }
        drive.roads.roads = [road("Autre", (-900, 15), (900, 15))]
        wait()
        drive.roads.roads = [road("Autre", (-900, 60), (900, 60)), road("Rue", (-20, -900), (-20, 900)),
                             .init(name: "", isOneWay: false, isMinor: true, points: [.init(x: 5, y: -50), .init(x: 5, y: 50)])]
        wait()
        XCTAssertEqual(plane.point(drive.frame.car.coordinate).x, -20, accuracy: 2)
        XCTAssertEqual(drive.frame.street, "Rue")
    }

    /// Garée, elle se range contre le trottoir ; à un simple feu rouge, elle reste dans sa voie.
    func testAParkedCarPullsOverToTheKerb() {
        var (walk, p) = parkedOnTheStreet()
        let plane = LocalPlane(origin: home)
        walk.drive.kerbs = [.init(points: [.init(x: -900, y: 0), .init(x: 900, y: 0)], offset: 3.7)]
        go(&walk, from: &p, bearing: 90, speed: 0, seconds: 20)
        XCTAssertFalse(walk.drive.isParked)
        XCTAssertEqual(plane.point(walk.drive.frame.car.coordinate).y, -1.5, accuracy: 1)
        go(&walk, from: &p, bearing: 0, speed: 1.4, seconds: 10, activity: .onFoot)
        XCTAssertEqual(plane.point(walk.drive.frame.car.coordinate).y, -3.7, accuracy: 0.1)
        XCTAssertTrue(walk.drive.isSettled)
    }

    func testDrivingOffAgainMovesTheCar() {
        var (walk, p) = parkedOnTheStreet()
        go(&walk, from: &p, bearing: 0, speed: 1.4, seconds: 20, activity: .onFoot)
        go(&walk, from: &p, bearing: 180, speed: 1.4, seconds: 20, activity: .onFoot)
        go(&walk, from: &p, bearing: 90, speed: 9, seconds: 8)
        XCTAssertFalse(walk.drive.isParked)
        XCTAssertEqual(LocalPlane(origin: home).point(walk.drive.frame.car.coordinate).x, p.x + 9, accuracy: 6)
    }

    /// Une cour de ferme à 60 m de la route : la voiture y entre, s'y gare et y reste.
    func testTheCarCanLeaveTheRoad() {
        var (walk, p) = parkedOnTheStreet()
        go(&walk, from: &p, bearing: 90, speed: 8, seconds: 10)
        go(&walk, from: &p, bearing: 0, speed: 5, seconds: 12)
        go(&walk, from: &p, bearing: 90, speed: 4, seconds: 6)
        go(&walk, from: &p, bearing: 90, speed: 0, seconds: 5)
        let plane = LocalPlane(origin: home), spot = plane.point(walk.drive.frame.car.coordinate)
        XCTAssertEqual((spot - p).length, 0, accuracy: 7)
        go(&walk, from: &p, bearing: 180, speed: 1.4, seconds: 60, activity: .onFoot)
        XCTAssertEqual((plane.point(walk.drive.frame.car.coordinate) - spot).length, 0, accuracy: 0.01)
    }

    // MARK: Bandes

    /// Rue vers le nord : deux bandes en face, une ligne centrale, puis deux bandes dans notre sens.
    private var avenue: LaneMap {
        func line(_ x: Double) -> [PlanePoint] { [.init(x: x, y: -60), .init(x: x, y: 60)] }
        return LaneMap(lines: [line(-3.5), line(0), line(3.5)],
                       surfaces: [[.init(x: -7, y: -60), .init(x: 7, y: -60), .init(x: 7, y: 60), .init(x: -7, y: 60), .init(x: -7, y: -60)]])
    }

    private func lane(_ map: LaneMap, measured: Double, isOneWay: Bool = false, left: Bool = false, current: Double? = nil) -> Double? {
        map.offset(at: .init(x: 0, y: 0), right: .init(x: 1, y: 0), isOneWay: isOneWay, drivesOnLeft: left, measured: measured, current: current)
    }

    func testTheCarStaysInALaneGoingItsWay() throws {
        XCTAssertEqual(try XCTUnwrap(lane(avenue, measured: -2)), 1.75, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(lane(avenue, measured: 6)), 5.25, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(lane(avenue, measured: -4, isOneWay: true)), -5.25, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(lane(avenue, measured: 2, left: true)), -1.75, accuracy: 0.01)
    }

    func testTheCarDoesNotHesitateBetweenTwoLanes() throws {
        XCTAssertEqual(try XCTUnwrap(lane(avenue, measured: 3.8, current: 1.75)), 1.75, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(lane(avenue, measured: 5, current: 1.75)), 5.25, accuracy: 0.01)
    }

    func testANarrowStreetWithoutLanesKeepsTheCarOnItsSide() throws {
        var street = avenue
        street.lines = []
        XCTAssertEqual(try XCTUnwrap(lane(street, measured: 0)), 1.75, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(lane(street, measured: 0, isOneWay: true)), 0, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(lane(street, measured: 4)), 4, accuracy: 0.01)
        XCTAssertNil(lane(LaneMap(), measured: 0))
    }

    /// La carte est découpée en carreaux : leur limite au milieu de la rue n'est pas un trottoir.
    func testTheEdgeOfAMapTileIsNotACurb() throws {
        func slab(_ a: Double, _ b: Double) -> [PlanePoint] { [.init(x: a, y: -60), .init(x: b, y: -60), .init(x: b, y: 60), .init(x: a, y: 60), .init(x: a, y: -60)] }
        let map = LaneMap(surfaces: [slab(-7, 2), slab(1.5, 7)])
        XCTAssertEqual(try XCTUnwrap(lane(map, measured: 0)), 1.75, accuracy: 0.01)
    }

    func testOnlyNumbersSeenOnSignsAreShown() {
        for ref in ["N4", "E411", "I 5", "12", "D 906A"] { XCTAssertEqual(StreetName.number(ref), ref) }
        XCTAssertEqual(StreetName.number("E40;A3"), "E40")
        for ref in ["A 004.466", "", "Bretelle", "123456"] { XCTAssertEqual(StreetName.number(ref), "") }
    }

    /// Dix mètres sur une autre rue, au passage d'un carrefour, ne changent pas l'étiquette.
    func testAShortPieceOfAnotherStreetDoesNotChangeTheName() {
        let plane = LocalPlane(origin: home)
        var drive = LiveDrive(start: reading(plane, 0, 0, at: 0)), names: [String] = []
        drive.roads.roads = [road("Longue", (-100, 0), (150, 0)), road("Courte", (150, 0), (160, 0)), road("Longue", (160, 0), (300, 0)), road("Suivante", (300, 0), (600, 0))]
        for image in 0..<(45 * 60) {
            let now = Double(image) / 60
            if image % 60 == 0, image > 0 { drive.receive(reading(plane, now * 10, 0, at: now)) }
            drive.advance(to: now)
            if names.last != drive.frame.street { names.append(drive.frame.street) }
        }
        XCTAssertEqual(names.filter { !$0.isEmpty }, ["Longue", "Suivante"])
    }

    func testStreetNamesKeepOneLanguage() {
        XCTAssertEqual(StreetName.short("Rue Ducale – Hertogstraat", language: "fr-BE"), "Rue Ducale")
        XCTAssertEqual(StreetName.short("Rue Ducale – Hertogstraat", language: "nl-BE"), "Hertogstraat")
        XCTAssertEqual(StreetName.short("Rue Haute - Hoogstraat / Rue Haute - Oude Hoogstraat", language: "fr"), "Rue Haute")
        XCTAssertEqual(StreetName.short("Avenue Jean-Jaurès", language: "fr"), "Avenue Jean-Jaurès")
    }

    // MARK: Accroche à la route

    private func road(_ name: String, _ a: (Double, Double), _ b: (Double, Double), oneWay: Bool = false, minor: Bool = false) -> RoadNetwork.Road {
        .init(name: name, isOneWay: oneWay, isMinor: minor, points: [.init(x: a.0, y: a.1), .init(x: b.0, y: b.1)])
    }

    func testTheCarTakesTheRoadGoingItsWay() {
        let network = RoadNetwork(roads: [road("Est", (-100, 0), (100, 0)), road("Nord", (0, -100), (0, 100))])
        let east = network.match(.init(x: 4, y: 6), course: 85, isCourseKnown: true, accuracy: 5, previous: nil)
        XCTAssertEqual(east?.name, "Est")
        let west = network.match(.init(x: 4, y: 6), course: 268, isCourseKnown: true, accuracy: 5, previous: nil)
        XCTAssertEqual(west?.bearing ?? 0, 270, accuracy: 0.01)
        XCTAssertEqual(network.match(.init(x: 4, y: 6), course: 2, isCourseKnown: true, accuracy: 5, previous: nil)?.name, "Nord")
        XCTAssertNil(network.match(.init(x: 60, y: 60), course: 90, isCourseKnown: true, accuracy: 5, previous: nil))
    }

    func testTheCarDoesNotHopBetweenParallelRoads() {
        let network = RoadNetwork(roads: [road("Avenue", (-100, 0), (100, 0)), road("Contre-allée", (-100, 10), (100, 10)),
                                          road("Parking", (-100, 4), (100, 4), minor: true)])
        let near = PlanePoint(x: 0, y: 5)
        func on(_ y: Double) -> RoadNetwork.Match { .init(point: .init(x: -1, y: y), bearing: 90, name: "") }
        XCTAssertEqual(network.match(near, course: 90, isCourseKnown: true, accuracy: 5, previous: on(0))?.name, "Avenue")
        XCTAssertEqual(network.match(near, course: 90, isCourseKnown: true, accuracy: 5, previous: on(10))?.name, "Contre-allée")
        XCTAssertEqual(network.match(.init(x: 0, y: 12), course: 90, isCourseKnown: true, accuracy: 5, previous: on(0))?.name, "Contre-allée")
    }

    func testTheTrailFollowsTheCarAndForgetsJumps() throws {
        var trail = FreeTrail()
        for x in stride(from: 0.0, through: 200, by: 1) { trail.add(.init(x: x, y: 0), height: 0) }
        let line = try XCTUnwrap(trail.line(to: .init(x: 200, y: 0), gap: 5, length: 70))
        XCTAssertEqual(line.points.last?.x ?? 0, 195, accuracy: 0.01)
        XCTAssertEqual(line.points.first?.x ?? 0, 125, accuracy: 3)
        trail.add(.init(x: 5000, y: 0), height: 0)
        XCTAssertNil(trail.line(to: .init(x: 5000, y: 0), gap: 5, length: 70))
    }
}
