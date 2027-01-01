import CoreLocation

/// Suit la vraie voiture. Le GPS parle une fois par seconde, et toujours du passé : entre deux mesures, on prolonge
/// le mouvement jusqu'à maintenant avec l'allure et la rotation. Ne connaît ni la carte ni l'iPhone, donc testable.
struct LiveDrive {
    /// Une mesure moins précise ferait sauter la voiture d'une rue à l'autre.
    static let worstAccuracy = 60.0
    private static let cameraResponse = 0.8
    /// Aucune voiture ne va aussi vite : au-delà, c'est une mesure fausse.
    private static let impossibleSpeed = 90.0
    /// Sans mesure pendant ce temps, la voiture commence à ralentir.
    private static let patience = 1.6

    let plane: LocalPlane
    private(set) var frame: DriveEngine.Frame
    var roads = RoadNetwork() { didSet { (nearby, hasNewRoads) = (nil, true) } }
    private var hasNewRoads = false
    var lanes = LaneMap() { didSet { lanePlace = nil } }

    // Estimation libre : là où la voiture se trouve d'après les capteurs.
    private var place: PlanePoint
    private var heading: Double
    private var speed = 0.0
    private var acceleration = 0.0
    /// Rotation en degrés par seconde, vers la droite.
    private var rate = 0.0
    private var past: [(time: TimeInterval, place: PlanePoint, heading: Double)] = []

    private var lastReading: GPSReading
    /// Position de la mesure d'avant.
    private var lastPlace = PlanePoint(x: 0, y: 0)
    private var isStill = true
    /// Garée : on est à pied, chez soi ou au bureau. Un feu rouge n'est qu'un arrêt.
    private(set) var isParked = true
    private var hasDriven = false
    private var evidence = 0
    /// Là où l'on a commencé à rouler, et la distance que l'allure annonce depuis.
    private var departure = (place: PlanePoint(x: 0, y: 0), expected: 0.0)
    private var stoppedAt: TimeInterval?
    private var activity: Activity?
    private var bestAccuracy: Double
    private var openedAt: TimeInterval
    /// Au-delà, ce n'est plus un piéton. En m/s, jamais affiché.
    private static let drivingSpeed = 3.5
    private var isCourseKnown = false
    private var hasOutlier = false
    /// Point de repère pour déduire la direction du déplacement quand le GPS ne la donne pas.
    private var landmark: PlanePoint

    // Gyroscope de l'iPhone, s'il y en a un.
    private var gyro: (rate: Double, time: TimeInterval)?
    private var gyroErrors = 0
    private var distrustGyroUntil = -Double.infinity

    // Rue et bande.
    private var nearby: (network: RoadNetwork, center: PlanePoint)?
    private var match: RoadNetwork.Match?
    /// Décalage habituel entre l'estimation et la route : on le garde en traversant un carrefour.
    private var bias = PlanePoint(x: 0, y: 0)
    /// Position en travers de la rue, vers la droite : mesurée par le GPS, puis affichée.
    private var sideways: Double?
    private var laneOffset = 0.0
    private var lane: (offset: Double, bearing: Double)?
    private var lanePlace: PlanePoint?
    /// Nom de la rue où l'on vient d'arriver, et distance parcourue depuis.
    private var nextName = "", nextNameDistance = 0.0

    private var shown: PlanePoint
    private var isPlaced = false
    /// Dernier endroit où la voiture a été posée d'un coup.
    private var spot: (place: PlanePoint, bearing: Double)?
    private var clock: TimeInterval?

    /// Bord de rue où l'on se gare : l'axe de la rue, et la distance entre cet axe et les places.
    struct Kerb { var points: [PlanePoint]; var offset: Double }
    var kerbs: [Kerb] = [] { didSet { isAtKerb = false } }
    private var isAtKerb = false

    init(start: GPSReading) {
        plane = LocalPlane(origin: start.coordinate)
        lastReading = start
        bestAccuracy = start.accuracy
        openedAt = start.time
        evidence = (start.speed ?? 0) >= Self.drivingSpeed ? 1 : 0
        place = plane.point(start.coordinate)
        landmark = place
        departure.place = place
        shown = place
        heading = start.course ?? 0
        isCourseKnown = start.course != nil
        frame = .init(car: CarPose(coordinate: start.coordinate, bearing: heading), cameraBearing: heading, distance: 0, street: "")
    }

    /// Vrai quand la voiture est arrêtée et que plus rien ne bouge à l'écran.
    var isSettled: Bool {
        speed == 0 && (isPlaced || roads.roads.isEmpty) && (!isParked || isAtKerb) && abs(Angle.delta(from: frame.cameraBearing, to: frame.car.bearing)) < 0.05
    }

    /// On roule déjà : l'écran ne doit pas faire attendre. Une allure annoncée ne suffit pas : en intérieur, le GPS en invente.
    var isOnTheMove: Bool { !isParked }

    /// La voiture est dans la bonne rue. À l'ouverture, la première position peut tomber une rue à côté : on laisse trois secondes au GPS.
    var isFound: Bool {
        guard isPlaced, let clock else { return false }
        return isOnTheMove || bestAccuracy <= 15 || clock - openedAt > Self.settlingTime
    }
    private static let settlingTime = 3.0

    // MARK: Mesures

    /// Rotation mesurée par l'iPhone, en degrés par seconde. Elle voit un virage une à deux secondes avant le GPS.
    mutating func turn(rate: Double) {
        guard let clock else { return }
        gyro = (rate, clock)
    }

    mutating func receive(_ reading: GPSReading) {
        guard reading.accuracy > 0, reading.accuracy <= Self.worstAccuracy, reading.time > lastReading.time else { return }
        let dt = reading.time - lastReading.time
        let measured = plane.point(reading.coordinate), moved = (measured - plane.point(lastReading.coordinate)).length
        // À l'ouverture, une première position vague peut être loin de la vraie : cet écart-là n'est pas un déplacement.
        let doubt = isWaiting ? reading.accuracy + lastReading.accuracy : 0
        if (moved - doubt) / dt > Self.impossibleSpeed {
            // Un point aberrant isolé s'oublie ; s'il se confirme, c'est qu'on est vraiment ailleurs.
            if hasOutlier { isParked ? (lastReading = reading) : restart(at: reading) }
            hasOutlier.toggle()
            return
        }
        hasOutlier = false
        let before = lastReading.speed ?? speed, now = reading.speed ?? moved / dt
        lastPlace = plane.point(lastReading.coordinate)
        lastReading = reading
        // Longue absence : a-t-on roulé ou marché pendant que l'app était fermée ?
        let hasDrivenAway = dt > 6 && moved > 150 && (moved / dt > 2.5 || moved > 1500)

        if isParked {
            guard drives(reading, speed: now, moved: moved, dt: dt) else {
                hasDrivenAway ? restart(at: reading) : waitParked(reading, at: measured)
                return
            }
            isParked = false
            hasDriven = true
            nearby = nil
            // Premier départ : jusqu'ici, son sens était deviné. On la tourne d'un coup au lieu de lui faire faire une boucle.
            if !isCourseKnown { isPlaced = false }
            if (measured - place).length > 40 { restart(at: reading) } else { moveAll(by: measured - place) }
        } else {
            // Sortie de tunnel ou retour dans l'app : on repart de là, sans traverser la ville à toute allure.
            if hasDrivenAway {
                restart(at: reading)
                isParked = now < Self.drivingSpeed
                return
            }
            if activity == .onFoot && now < 4 || dt > 60 && now < Self.drivingSpeed { return park() }
        }

        // À l'arrêt, le GPS continue de flotter, et le conducteur peut descendre : on ne repart pas à l'allure d'un piéton.
        isStill = isStill ? now < (activity == .inVehicle ? 1.2 : 2.2) : now < 0.6
        if isStill {
            (speed, acceleration, rate) = (0, 0, 0)
            stoppedAt = stoppedAt ?? reading.time
            if let stoppedAt, reading.time - stoppedAt > 90 { park() }
            return
        }
        stoppedAt = nil
        speed = now
        acceleration = min(max((now - before) / dt, -4), 3)

        let then = state(at: reading.time)
        correctHeading(course(of: reading, at: measured), was: then.heading, dt: dt)
        // Plus le GPS se dit précis, plus on le croit.
        let trust = min(max(3 / (reading.accuracy + 1), 0.12), 0.5)
        let error = measured - then.place
        moveAll(by: error.length > 40 ? error : error * trust)
    }

    private mutating func moveAll(by shift: PlanePoint) {
        place = place + shift
        for i in past.indices { past[i].place = past[i].place + shift }
    }

    // MARK: Garée ou en route

    /// Ce que l'iPhone comprend de nos mouvements, si on l'y autorise.
    enum Activity { case onFoot, inVehicle }

    mutating func sense(_ activity: Activity?) { self.activity = activity }

    /// Garée, la voiture ne repart que si l'on roule vraiment : ni un piéton, ni un GPS qui flotte dans une maison.
    private mutating func drives(_ reading: GPSReading, speed: Double, moved: Double, dt: TimeInterval) -> Bool {
        let isWalking = activity == .onFoot && speed < 7, enough = activity == .inVehicle ? 1.5 : Self.drivingSpeed
        // Le déplacement doit confirmer l'allure annoncée.
        guard !isWalking, reading.accuracy <= 35, speed >= enough, moved > speed * min(dt, 3) * 0.4,
              !isWaiting || reading.speed != nil else { evidence = 0; return false }
        if evidence == 0 { departure = (lastPlace, 0) }
        evidence += 1
        departure.expected += speed * dt
        if isWaiting { return evidence >= (reading.accuracy <= 10 ? 2 : 3) && hasTravelled(to: reading) }
        return evidence >= 2 || dt > 6 && speed > 6
    }

    /// À l'ouverture, la position se corrige d'elle-même de plusieurs dizaines de mètres, ce qui ressemble à un départ.
    /// Un vrai départ avance autant que l'allure mesurée le dit, et dans la direction annoncée.
    private func hasTravelled(to reading: GPSReading) -> Bool {
        let way = plane.point(reading.coordinate) - departure.place, far = departure.expected
        guard reading.accuracy <= 25, way.length > max(reading.accuracy * 0.6, far * 0.5), way.length < far * 2 + reading.accuracy else { return false }
        guard let course = reading.course else { return reading.accuracy <= 8 }
        return abs(Angle.delta(from: course, to: way.bearing)) < 45
    }

    /// L'app s'est ouverte alors qu'on ne roule pas : on est sans doute dans un bâtiment, et la voiture dans la rue.
    private var isWaiting: Bool { isParked && !hasDriven }

    /// Se range doucement contre le trottoir. Dans une cour ou à la campagne, la voiture reste où elle s'est arrêtée.
    private mutating func pullOver(_ dt: TimeInterval) {
        guard !isAtKerb else { return }
        let right = PlanePoint.direction(bearing: frame.car.bearing + 90), side = roads.drivesOnLeft ? -1.0 : 1.0
        var best: (gap: Double, shift: Double)?
        for kerb in kerbs {
            for (a, b) in zip(kerb.points, kerb.points.dropFirst()) {
                let ab = b - a, ap = shown - a, square = ab.x * ab.x + ab.y * ab.y
                guard square > 0 else { continue }
                let t = (ap.x * ab.x + ap.y * ab.y) / square, turn = abs(Angle.delta(from: ab.bearing, to: frame.car.bearing))
                guard 0...1 ~= t, min(turn, 180 - turn) < 20 else { continue }
                let gap = shown - (a + ab * t)
                guard gap.length < kerb.offset + 1.5, gap.length < best?.gap ?? .infinity else { continue }
                best = (gap.length, side * kerb.offset - (gap.x * right.x + gap.y * right.y))
            }
        }
        guard let best, abs(best.shift) > 0.02 else { return isAtKerb = true }
        shown = shown + right * (best.shift * (1 - exp(-dt / 0.6)))
        frame.car.coordinate = plane.coordinate(shown)
        frame.distance += 0.0001 // pour qu'elle soit redessinée
    }

    private mutating func park() {
        isAtKerb = false
        (speed, acceleration, rate, isStill, isParked, evidence, stoppedAt) = (0, 0, 0, true, true, 0, nil)
    }

    /// Une fois garée, la voiture reste là même si l'on s'éloigne à pied.
    /// Seule exception : à l'ouverture, le GPS met quelques secondes à devenir précis.
    private mutating func waitParked(_ reading: GPSReading, at measured: PlanePoint) {
        guard !hasDriven, reading.time - openedAt < 60,
              reading.accuracy <= bestAccuracy * (reading.time - openedAt < Self.settlingTime ? 1.2 : 0.7) else { return }
        bestAccuracy = min(bestAccuracy, reading.accuracy)
        guard (measured - place).length > 5 else { return }
        (place, past, isPlaced) = (measured, [], false)
        frame.street = "" // le nom de la nouvelle rue s'affiche sans attendre
    }

    private mutating func course(of reading: GPSReading, at p: PlanePoint) -> Double? {
        let way = p - landmark
        guard way.length > max(reading.accuracy, 8) else { return reading.course }
        landmark = p
        return reading.course ?? way.bearing
    }

    private mutating func correctHeading(_ course: Double?, was: Double, dt: TimeInterval) {
        guard let course else { return }
        let error = Angle.delta(from: was, to: course)
        if !isCourseKnown {
            isCourseKnown = true
            heading = course
            past = []
            return
        }
        guard hasGyro else {
            // Sans gyroscope, la rotation se déduit des directions successives.
            heading = Angle.normalized(heading + error * 0.8)
            rate = min(max(error / dt, -45), 45)
            return shiftPast(by: error * 0.8)
        }
        // Un téléphone qu'on prend en main tourne sans la voiture : au bout de deux désaccords, on ne l'écoute plus.
        gyroErrors = abs(error) > 35 ? gyroErrors + 1 : 0
        if gyroErrors >= 2, let clock { distrustGyroUntil = clock + 6; gyroErrors = 0 }
        let trust = gyroErrors > 0 || abs(error) > 90 ? 0.8 : 0.25
        heading = Angle.normalized(heading + error * trust)
        shiftPast(by: error * trust)
    }

    private mutating func shiftPast(by angle: Double) {
        for i in past.indices { past[i].heading = Angle.normalized(past[i].heading + angle) }
    }

    private func state(at time: TimeInterval) -> (place: PlanePoint, heading: Double) {
        let known = past.last { $0.time <= time } ?? past.first
        return known.map { ($0.place, $0.heading) } ?? (place, heading)
    }

    private var hasGyro: Bool {
        guard let gyro, let clock else { return false }
        return clock - gyro.time < 0.3 && clock > distrustGyroUntil
    }

    private mutating func restart(at reading: GPSReading) {
        place = plane.point(reading.coordinate)
        landmark = place
        (speed, acceleration, rate, isStill) = (0, 0, 0, true)
        heading = reading.course ?? heading
        isCourseKnown = reading.course != nil
        (past, match, sideways, lane, lanePlace) = ([], nil, nil, nil, nil)
        bias = .init(x: 0, y: 0)
        isPlaced = false
        frame.cameraBearing = heading
    }

    // MARK: Animation

    /// `now` : même horloge que les mesures.
    mutating func advance(to now: TimeInterval) {
        if clock == nil, now - openedAt > 2 {
            // L'iPhone commence souvent par une position d'il y a quelques secondes : elle ne dit rien de la précision d'aujourd'hui.
            (openedAt, bestAccuracy) = (now, Self.worstAccuracy)
        }
        let dt = min(max(now - (clock ?? now), 0), 0.1)
        clock = now
        predict(dt, now: now)
        let target = target(dt)
        // La carte affine ses rues au fil des secondes : une voiture qui attend suit leur tracé le plus précis.
        if isWaiting, hasNewRoads, target.isOnRoad, let spot, (target.place - spot.place).length > 1
            || abs(Angle.delta(from: spot.bearing, to: target.bearing)) > 3 { isPlaced = false }
        hasNewRoads = false
        if isPlaced { follow(target, dt: dt) } else { put(target) }
        if isParked, isPlaced { pullOver(dt) }
        let gain = 1 - exp(-dt / Self.cameraResponse)
        frame.cameraBearing = Angle.normalized(frame.cameraBearing + Angle.delta(from: frame.cameraBearing, to: frame.car.bearing) * gain)
    }

    /// Prolonge le mouvement jusqu'à maintenant.
    private mutating func predict(_ dt: TimeInterval, now: TimeInterval) {
        guard !isStill || speed > 0 else { return }
        let silence = now - lastReading.time
        if silence < Self.patience {
            speed = max(speed + acceleration * dt, 0)
        } else {
            // Signal perdu : la voiture ralentit sur sa lancée au lieu de se figer ou de partir au loin.
            speed = speed < 0.3 ? 0 : speed * exp(-dt / 1.3)
        }
        if hasGyro, let gyro {
            // Une voiture ne pivote pas sur place : au-delà, c'est le téléphone qui bouge.
            let most = min(60, speed / 4.5 * 180 / .pi, 5 / max(speed, 0.1) * 180 / .pi)
            rate = min(max(gyro.rate, -most), most)
        } else {
            rate *= exp(-dt / 0.6)
        }
        heading = Angle.normalized(heading + rate * dt)
        place = place + PlanePoint.direction(bearing: heading) * (speed * dt)
        past.append((now, place, heading))
        if past.count > 240 { past.removeFirst(60) }
    }

    /// Où dessiner la voiture : dans sa bande quand elle suit une rue, librement quand elle tourne.
    private mutating func target(_ dt: TimeInterval) -> (place: PlanePoint, bearing: Double, isOnRoad: Bool) {
        if nearby == nil || (nearby.map { ($0.center - place).length > 20 } ?? true) { nearby = (roads.near(place, within: isWaiting ? 140 : 65), place) }
        let network = nearby?.network ?? roads
        match = network.match(place, course: heading, isCourseKnown: isCourseKnown && !isWaiting,
                              accuracy: isWaiting ? 120 : max(lastReading.accuracy, 18), previous: match,
                              farthest: isWaiting ? 120 : 40)
        let travelled = speed * dt
        guard let match else {
            bias = bias * exp(-travelled / 30)
            return (place + bias, heading, false)
        }
        // Dans un virage entre deux rues, aucune des deux n'est la bonne : on lâche la première pour rejoindre la seconde.
        // On regarde un peu en avance : une voiture qui commence à tourner s'écarte déjà de sa rue.
        let away = Angle.delta(from: match.bearing, to: heading)
        let coming = abs(away + rate * 0.35)
        // Dans une cour, un champ ou un grand parking, le GPS reste loin de la rue : on ne l'y ramène pas de force.
        let across = PlanePoint.direction(bearing: match.bearing + 90), apart = place - match.point
        let offLane = abs(apart.x * across.x + apart.y * across.y - laneOffset), beyond = (apart - across * (apart.x * across.x + apart.y * across.y)).length
        let inReach = isWaiting ? 1 : min(max((lastReading.accuracy * 1.5 + 12 - max(offLane, beyond)) / 6, 0), 1)
        let grip = inReach * (isCourseKnown && !isWaiting ? min(max((30 - max(coming, match.turn * 0.7)) / 20, 0), 1) : 1)
        name(match, grip: grip, travelled: travelled)

        let right = PlanePoint.direction(bearing: match.bearing + 90), gap = place - match.point
        let side = gap.x * right.x + gap.y * right.y
        if grip > 0.9 { sideways = sideways.map { $0 + (side - $0) * (1 - exp(-travelled / 40)) } ?? side } else { sideways = nil }
        chooseLane(match, right: right, travelled: travelled)

        let onRoad = match.point + right * laneOffset
        if grip > 0.9 { bias = onRoad - place } else { bias = bias * exp(-travelled / 30) }
        if grip > 0.9, isCourseKnown, speed > 0 {
            // La rue corrige la dérive du gyroscope, et guide seule quand le GPS se tait.
            let pull = lastReading.time + Self.patience < (clock ?? 0) ? 0.3 : 2.0
            heading = Angle.normalized(heading + Angle.delta(from: heading, to: match.bearing) * (1 - exp(-dt / pull)))
        }
        let free = place + bias
        let bearing = isCourseKnown && !isWaiting ? Angle.normalized(heading + Angle.delta(from: heading, to: match.bearing) * grip) : match.bearing
        return (free + (onRoad - free) * grip, bearing, true)
    }

    /// Un nouveau nom attend quelques mètres : en traversant un carrefour ou en faisant demi-tour, on frôle d'autres rues.
    /// Une bretelle sans nom ne vide pas l'étiquette tout de suite. À l'arrêt, seule une carte plus précise change le nom.
    private mutating func name(_ match: RoadNetwork.Match, grip: Double, travelled: Double) {
        guard grip > 0.4 else { return }
        if match.name == nextName { nextNameDistance += travelled } else { (nextName, nextNameDistance) = (match.name, 0) }
        guard match.name != frame.street else { return }
        if frame.street.isEmpty || isWaiting && hasNewRoads && !match.name.isEmpty || nextNameDistance > (match.name.isEmpty ? 150 : 20) { frame.street = match.name }
    }

    private mutating func chooseLane(_ match: RoadNetwork.Match, right: PlanePoint, travelled: Double) {
        if (lanePlace.map { ($0 - match.point).length > 3 } ?? true) {
            lanePlace = match.point
            if let found = lanes.offset(at: match.point, right: right, isOneWay: match.isOneWay, drivesOnLeft: roads.drivesOnLeft,
                                        measured: sideways ?? 0, current: lane?.offset) {
                lane = (found, match.bearing)
            } else if lane.map({ abs(Angle.delta(from: $0.bearing, to: match.bearing)) > 40 }) ?? true {
                // Nouvelle rue dont la carte ne montre pas les bandes : un peu du bon côté.
                lane = (match.isOneWay ? 0 : roads.drivesOnLeft ? -1.5 : 1.5, match.bearing)
            }
        }
        let wanted = lane?.offset ?? 0
        // On change de bande en glissant, jamais d'un coup.
        let slide = (wanted - laneOffset) * (1 - exp(-travelled / 15)), most = 0.12 * travelled
        laneOffset = isPlaced ? laneOffset + min(max(slide, -most), most) : wanted
    }

    /// Avance avec la voiture, et rattrape l'écart en douceur : jamais de saut, de recul ni de glissade de côté.
    private mutating func follow(_ target: (place: PlanePoint, bearing: Double, isOnRoad: Bool), dt: TimeInterval) {
        guard speed > 0 else { return }
        let step = speed * dt, gap = target.place - shown
        if gap.length > 60 { return put(target) }
        let turned = Angle.delta(from: frame.car.bearing, to: target.bearing)
        let most = min(speed / 4 * 180 / .pi, 100) * dt
        let bearing = Angle.normalized(frame.car.bearing + min(max(turned * (1 - exp(-dt / 0.12)), -most), most))
        let ahead = PlanePoint.direction(bearing: bearing), right = PlanePoint.direction(bearing: bearing + 90)
        let gain = 1 - exp(-dt / 0.5)
        let along = min(max((gap.x * ahead.x + gap.y * ahead.y) * gain, -0.8 * step), 0.8 * step)
        let across = min(max((gap.x * right.x + gap.y * right.y) * gain, -0.25 * step), 0.25 * step)
        let move = ahead * (step + along) + right * across
        shown = shown + move
        frame.distance += move.length
        frame.car = CarPose(coordinate: plane.coordinate(shown), bearing: bearing)
    }

    private mutating func put(_ target: (place: PlanePoint, bearing: Double, isOnRoad: Bool)) {
        // À l'ouverture, la voiture attend de connaître les rues pour se poser sur la sienne.
        if target.isOnRoad || speed > 0 { isPlaced = true }
        shown = target.place
        spot = (target.place, target.bearing)
        isAtKerb = false
        frame.car = CarPose(coordinate: plane.coordinate(shown), bearing: target.bearing)
        // Posée ailleurs avant même d'avoir roulé : la caméra est tout de suite derrière elle, sans tourner autour.
        if isWaiting { frame.cameraBearing = target.bearing }
        frame.distance += 0.001
    }
}
