import CoreLocation
import Observation
import UIKit

/// Relie le trajet et la caméra à l'écran, au rythme de l'affichage.
@MainActor
@Observable
final class DriveController {
    private(set) var isPlaying = false
    private(set) var isFollowing = true
    private(set) var is3D = true
    /// Vrai si le bouton de recentrage a une utilité.
    private(set) var canRecenter = false
    /// Au lancement, la position se précise et la ville se dessine : on ne montre la carte qu'après.
    private(set) var isOpening = false

    let trip: Trip
    /// Itinéraire à suivre ; absent en balade libre.
    let path: RoutePath?
    let plane: LocalPlane
    let arrows: [TurnArrow]
    let start: DriveEngine.Frame
    /// Voiture affichée ; la changer se voit tout de suite sur la carte.
    @ObservationIgnored var style: CarStyle { didSet { refresh() } }

    @ObservationIgnored weak var scene: MapScene? { didSet { refresh() } }
    /// Carte d'un autre thème, qui se prépare sous la première.
    @ObservationIgnored weak var nextScene: MapScene? { didSet { refresh() } }
    @ObservationIgnored weak var touches: MapTouches.TouchView?
    @ObservationIgnored private(set) var rig = CameraRig()
    @ObservationIgnored private var gesture = MapGesture()
    @ObservationIgnored private var motion: Motion
    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var lastTimestamp: CFTimeInterval?
    @ObservationIgnored private var isRigFrozen = false
    @ObservationIgnored private lazy var motionSource = MotionSource()
    /// Écart entre l'horloge de l'écran et celle du GPS.
    @ObservationIgnored private var clockOffset = 0.0

    /// Ce qui fait avancer la voiture : la simulation ou le GPS.
    private enum Motion {
        case demo(DriveEngine, SimulatedDrive)
        case live(LiveDrive)

        var frame: DriveEngine.Frame {
            switch self {
            case .demo(let engine, _): engine.frame
            case .live(let drive): drive.frame
            }
        }

        var isFinished: Bool { if case .demo(let engine, _) = self { engine.isFinished } else { false } }
        var isSettled: Bool { if case .live(let drive) = self { drive.isSettled } else { false } }
    }

    var isLive: Bool { trip == .live }

    init?(route: DemoRoute, style: CarStyle) {
        guard let path = RoutePath.load(named: route.rawValue) else { return nil }
        trip = .demo(route)
        self.style = style
        self.path = path
        plane = path.plane
        arrows = path.steps.compactMap { TurnArrow(step: $0, path: path) }
        let drive = SimulatedDrive(path: path), engine = DriveEngine(drive: drive)
        motion = .demo(engine, drive)
        start = engine.frame
    }

    /// Balade libre, à partir de la première position reçue.
    init(live reading: GPSReading, style: CarStyle) {
        let drive = LiveDrive(start: reading)
        trip = .live
        self.style = style
        path = nil
        plane = drive.plane
        arrows = []
        motion = .live(drive)
        start = drive.frame
        isOpening = true
        play()
    }

    /// Se termine quand la carte peut être montrée. En roulant, la position suffit : le conducteur ne doit pas attendre.
    func open() async {
        let start = Date()
        while isOpening, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(100))
            guard case .live(let drive) = motion else { break }
            let isReady = drive.isFound && (drive.isOnTheMove || scene?.isReady == true) && scene != nil
            if isReady || Date().timeIntervalSince(start) > (drive.isOnTheMove ? 2.5 : 5) { break }
        }
        isOpening = false
    }

    // MARK: Position réelle

    func receive(_ reading: GPSReading) {
        guard case .live(var drive) = motion else { return }
        drive.sense(motionSource.activity)
        drive.receive(reading)
        motion = .live(drive)
        startLink()
    }

    func use(_ roads: RoadNetwork) {
        guard case .live(var drive) = motion else { return }
        drive.roads = roads
        motion = .live(drive)
    }

    func use(_ lanes: LaneMap) {
        guard case .live(var drive) = motion else { return }
        drive.lanes = lanes
        motion = .live(drive)
    }

    func use(_ kerbs: [LiveDrive.Kerb]) {
        guard case .live(var drive) = motion else { return }
        drive.kerbs = kerbs
        motion = .live(drive)
        startLink()
    }

    // MARK: Trajet

    func toggle() { isPlaying ? pause() : play() }

    func play() {
        guard !isPlaying else { return }
        if case .demo(let engine, let drive) = motion, engine.isFinished { motion = .demo(DriveEngine(drive: drive), drive) }
        isPlaying = true
        if isLive { motionSource.start() }
        // On repart avec la voiture, même après avoir exploré la carte.
        if !isFollowing { recenter() }
        UIApplication.shared.isIdleTimerDisabled = true
        startLink()
    }

    /// Une vraie voiture ne se met pas en pause : seule la démo s'arrête.
    func pause() {
        if !isLive { halt() }
    }

    private func halt() {
        isPlaying = false
        if isLive { motionSource.stop() }
        UIApplication.shared.isIdleTimerDisabled = false
    }

    /// Arrêt complet, quand on quitte l'écran ou qu'on change de lieu.
    func stop() {
        halt()
        link?.invalidate()
        link = nil
    }

    // MARK: Caméra

    func toggle3D() {
        is3D.toggle()
        rig.is3D = is3D
        startLink()
    }

    /// L'utilisateur prend la main sur la carte : la caméra ne suit plus la voiture.
    private func releaseCamera() {
        guard isFollowing else { return }
        isFollowing = false
        rig.isFollowing = false
        updateRecenter()
    }

    func fingersDown(_ fingers: [MapGesture.Finger], tapCount: Int) {
        gesture.touch(fingers, tapCount: tapCount)
        startLink()
    }

    func fingersUp(_ fingers: [MapGesture.Finger], cancelled: Bool) {
        gesture.lift(fingers, cancelled: cancelled)
        startLink()
    }

    /// En roulant, deux doigts règlent la vue sans quitter la voiture. Sinon, la carte se déplace librement.
    private func apply(_ step: MapGesture.Step) {
        if isFollowing, isPlaying, step.kind != .drag {
            rig.adjust(by: step)
            updateRecenter()
        } else {
            releaseCamera()
            scene?.move(by: step, canTilt: is3D)
        }
    }

    private func updateRecenter() {
        let value = !isFollowing || rig.isTurned || rig.isFar
        if canRecenter != value { canRecenter = value }
    }

    func recenter() {
        guard let view = scene?.currentView else { return }
        gesture.stop()
        rig.recenter(from: view, to: motion.frame.car.coordinate)
        isFollowing = true
        updateRecenter()
        startLink()
    }

    var zoomOut: Double {
        get { rig.zoomOut }
        set {
            rig.zoomOut = rig.allowed(newValue)
            refresh()
        }
    }

    func refresh() {
        scene?.draw(motion.frame, rig: rig, style: style)
        if isFollowing { scene?.follow(motion.frame, rig: rig) }
        guard let nextScene else { return }
        nextScene.draw(motion.frame, rig: rig, style: style)
        if isFollowing { nextScene.follow(motion.frame, rig: rig) } else if let view = scene?.currentView { nextScene.show(view) }
    }

    // MARK: Animation

    private func startLink() {
        guard link == nil else { return }
        lastTimestamp = nil
        clockOffset = Date().timeIntervalSinceReferenceDate - CACurrentMediaTime()
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.preferredFrameRateRange = .init(minimum: 30, maximum: 60, preferred: 60)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func tick(_ link: CADisplayLink) {
        // Au retour d'arrière-plan, l'écart peut être énorme : on ne saute pas dans le trajet.
        let dt = min(link.targetTimestamp - (lastTimestamp ?? link.timestamp), 0.1)
        lastTimestamp = link.targetTimestamp
        if isPlaying { advance(by: dt, to: link.targetTimestamp + clockOffset) }
        // Après une image en retard, la caméra reprend où elle en était au lieu de sauter.
        let cameraStep = min(dt, 1.0 / 30)
        if let step = gesture.advance(to: touches?.fingers ?? [], by: cameraStep) { apply(step) }
        // Carte libre : elle s'incline ou s'aplatit sur place.
        if !isFollowing, rig.isMoving { scene?.lean(towards: is3D ? CameraRig.drivePitch : 0, by: cameraStep) }
        if !isRigFrozen { rig.advance(by: cameraStep) }
        refresh()
        if motion.isFinished { halt() }
        if !isPlaying || motion.isSettled, !rig.isMoving, !gesture.isActive {
            link.invalidate()
            self.link = nil
        }
    }

    private func advance(by dt: TimeInterval, to now: TimeInterval) {
        switch motion {
        case .demo(var engine, let drive):
            engine.advance(by: dt)
            motion = .demo(engine, drive)
        case .live(var drive):
            if let rate = motionSource.rate { drive.turn(rate: rate) }
            drive.advance(to: now)
            motion = .live(drive)
        }
    }

    #if DEBUG
    @ObservationIgnored let audit = CityAudit()

    func skip(_ seconds: TimeInterval) {
        guard !isLive else { return }
        for _ in 0..<Int(max(seconds, 0) * 10) { advance(by: 0.1, to: 0) }
        refresh()
    }

    /// Fige la transition 2D/3D à un instant donné, pour les captures.
    func freeze(blend: Double) {
        isRigFrozen = true
        rig.blend = blend
        refresh()
    }
    #endif
}
