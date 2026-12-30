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
    var roads = RoadNetwork() { didSet { nearby = nil } }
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
    private var isStill = true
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
    private var namelessDistance = 0.0

    private var shown: PlanePoint
    private var isPlaced = false
    private var clock: TimeInterval?

    init(start: GPSReading) {
        plane = LocalPlane(origin: start.coordinate)
        lastReading = start
        place = plane.point(start.coordinate)
        landmark = place
        shown = place
        heading = start.course ?? 0
        isCourseKnown = start.course != nil
        frame = .init(car: CarPose(coordinate: start.coordinate, bearing: heading), cameraBearing: heading, distance: 0, street: "")
    }

    /// Vrai quand la voiture est arrêtée et que plus rien ne bouge à l'écran.
    var isSettled: Bool {
        speed == 0 && (isPlaced || roads.roads.isEmpty) && abs(Angle.delta(from: frame.cameraBearing, to: frame.car.bearing)) < 0.05
    }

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
        if moved / dt > Self.impossibleSpeed {
            // Un point aberrant isolé s'oublie ; s'il se confirme, c'est qu'on est vraiment ailleurs.
            if hasOutlier { restart(at: reading) }
            hasOutlier.toggle()
            return
        }
        hasOutlier = false
        // Sortie de tunnel ou retour dans l'app : on repart de là, sans traverser la ville à toute allure.
        if dt > 6, moved > 150 { return restart(at: reading) }
        let before = lastReading.speed ?? speed
        lastReading = reading

        let now = reading.speed ?? moved / dt
        // À l'arrêt, le GPS continue de flotter autour de la voiture : on ne bouge plus.
        isStill = isStill ? now < 1.2 : now < 0.6
        if isStill {
            (speed, acceleration, rate) = (0, 0, 0)
            if (measured - place).length > max(reading.accuracy * 2.5, 30) { place = measured; past = []; isPlaced = false }
            return
        }
        speed = now
        acceleration = min(max((now - before) / dt, -4), 3)

        let then = state(at: reading.time)
        correctHeading(course(of: reading, at: measured), was: then.heading, dt: dt)
        // Plus le GPS se dit précis, plus on le croit.
        let trust = min(max(3 / (reading.accuracy + 1), 0.12), 0.5)
        let error = measured - then.place, shift = error.length > 40 ? error : error * trust
        place = place + shift
        for i in past.indices { past[i].place = past[i].place + shift }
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
        lastReading = reading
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
        let dt = min(max(now - (clock ?? now), 0), 0.1)
        clock = now
        predict(dt, now: now)
        let target = target(dt)
        if isPlaced { follow(target, dt: dt) } else { put(target) }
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
        if nearby == nil || (nearby.map { ($0.center - place).length > 20 } ?? true) { nearby = (roads.near(place, within: 65), place) }
        let network = nearby?.network ?? roads
        match = network.match(place, course: heading, isCourseKnown: isCourseKnown, accuracy: max(lastReading.accuracy, 18), previous: match)
        let travelled = speed * dt
        guard let match else {
            bias = bias * exp(-travelled / 30)
            return (place + bias, heading, false)
        }
        // Dans un virage entre deux rues, aucune des deux n'est la bonne : on lâche la première pour rejoindre la seconde.
        // On regarde un peu en avance : une voiture qui commence à tourner s'écarte déjà de sa rue.
        let away = Angle.delta(from: match.bearing, to: heading)
        let coming = abs(away + rate * 0.35)
        let grip = isCourseKnown ? min(max((30 - max(coming, match.turn * 0.7)) / 20, 0), 1) : 1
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
        let bearing = isCourseKnown ? Angle.normalized(heading + Angle.delta(from: heading, to: match.bearing) * grip) : match.bearing
        return (free + (onRoad - free) * grip, bearing, true)
    }

    /// Une bretelle sans nom ne vide pas l'étiquette tout de suite.
    private mutating func name(_ match: RoadNetwork.Match, grip: Double, travelled: Double) {
        guard grip > 0.4 else { return }
        namelessDistance = match.name.isEmpty ? namelessDistance + travelled : 0
        if !match.name.isEmpty || namelessDistance > 150 { frame.street = match.name }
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
        frame.car = CarPose(coordinate: plane.coordinate(shown), bearing: target.bearing)
        frame.distance += 0.001
    }
}
