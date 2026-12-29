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

    let route: DemoRoute
    let path: RoutePath
    let arrows: [TurnArrow]
    let start: DriveEngine.Frame
    /// Voiture affichée ; la changer se voit tout de suite sur la carte.
    @ObservationIgnored var style: CarStyle { didSet { refresh() } }

    @ObservationIgnored weak var scene: MapScene? { didSet { refresh() } }
    @ObservationIgnored private(set) var rig = CameraRig()
    @ObservationIgnored private let drive: SimulatedDrive
    @ObservationIgnored private var engine: DriveEngine
    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var lastTimestamp: CFTimeInterval?
    @ObservationIgnored private var isRigFrozen = false

    init?(route: DemoRoute, style: CarStyle) {
        guard let path = RoutePath.load(named: route.rawValue) else { return nil }
        self.route = route
        self.style = style
        self.path = path
        arrows = path.steps.compactMap { TurnArrow(step: $0, path: path) }
        drive = SimulatedDrive(path: path)
        engine = DriveEngine(drive: drive)
        start = engine.frame
    }

    // MARK: Trajet

    func toggle() { isPlaying ? pause() : play() }

    func play() {
        guard !isPlaying else { return }
        if engine.isFinished { engine = DriveEngine(drive: drive) }
        isPlaying = true
        UIApplication.shared.isIdleTimerDisabled = true
        startLink()
    }

    func pause() {
        isPlaying = false
        UIApplication.shared.isIdleTimerDisabled = false
    }

    /// Arrêt complet, quand on quitte l'écran ou qu'on change de lieu.
    func stop() {
        pause()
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
    func releaseCamera() {
        guard isFollowing else { return }
        isFollowing = false
        rig.isFollowing = false
    }

    func recenter() {
        guard let view = scene?.currentView else { return }
        rig.recenter(from: view)
        isFollowing = true
        startLink()
    }

    var zoomOut: Double {
        get { rig.zoomOut }
        set {
            rig.zoomOut = min(max(newValue, CameraRig.zoomRange.lowerBound), CameraRig.zoomRange.upperBound)
            refresh()
        }
    }

    func refresh() { scene?.draw(engine.frame, rig: rig, style: style) }

    // MARK: Animation

    private func startLink() {
        guard link == nil else { return }
        lastTimestamp = nil
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.preferredFrameRateRange = .init(minimum: 30, maximum: 60, preferred: 60)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func tick(_ link: CADisplayLink) {
        // Au retour d'arrière-plan, l'écart peut être énorme : on ne saute pas dans le trajet.
        let dt = min(link.targetTimestamp - (lastTimestamp ?? link.timestamp), 0.1)
        lastTimestamp = link.targetTimestamp
        if isPlaying { engine.advance(by: dt) }
        if !isRigFrozen { rig.advance(by: dt) }
        refresh()
        if engine.isFinished { pause() }
        if !isPlaying && !rig.isMoving {
            link.invalidate()
            self.link = nil
        }
    }

    #if DEBUG
    func skip(_ seconds: TimeInterval) {
        for _ in 0..<Int(max(seconds, 0) * 10) { engine.advance(by: 0.1) }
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
