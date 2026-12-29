import Observation
import UIKit

/// Relie le moteur de trajet à l'écran, au rythme de l'affichage.
@MainActor
@Observable
final class DriveController {
    private(set) var isPlaying = false
    private(set) var info: DriveInfo
    /// Recul demandé en pinçant l'écran : 0 au plus près, puis un niveau de zoom par unité.
    var zoomOut = 0.0 { didSet { refresh() } }
    static let maxZoomOut = 4.0
    let path: RoutePath
    let start: DriveEngine.Frame

    @ObservationIgnored var onFrame: ((DriveEngine.Frame) -> Void)?
    @ObservationIgnored private let drive: SimulatedDrive
    @ObservationIgnored private var engine: DriveEngine
    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var lastTimestamp: CFTimeInterval?

    init(path: RoutePath, cruise: Double) {
        self.path = path
        drive = SimulatedDrive(path: path, cruise: cruise)
        engine = DriveEngine(drive: drive)
        start = engine.frame
        info = DriveInfo(steps: path.steps, distance: 0, length: path.length)
    }

    func toggle() { isPlaying ? pause() : play() }

    func play() {
        guard !isPlaying else { return }
        if engine.isFinished { engine = DriveEngine(drive: drive) }
        isPlaying = true
        lastTimestamp = nil
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.preferredFrameRateRange = .init(minimum: 30, maximum: 60, preferred: 60)
        link.add(to: .main, forMode: .common)
        self.link = link
        UIApplication.shared.isIdleTimerDisabled = true
    }

    func pause() {
        link?.invalidate()
        link = nil
        isPlaying = false
        UIApplication.shared.isIdleTimerDisabled = false
    }

    /// Redessine l'image courante, par exemple quand la carte vient de se charger.
    func refresh() {
        onFrame?(engine.frame)
        let new = DriveInfo(steps: path.steps, distance: engine.frame.distance, length: path.length)
        if new != info { info = new }
    }

    #if DEBUG
    func skip(_ seconds: TimeInterval) {
        for _ in 0..<Int(max(seconds, 0) * 10) { engine.advance(by: 0.1) }
        refresh()
    }
    #endif

    @objc private func tick(_ link: CADisplayLink) {
        // Au retour d'arrière-plan, l'écart peut être énorme : on ne saute pas dans le trajet.
        let dt = min(link.targetTimestamp - (lastTimestamp ?? link.timestamp), 0.1)
        lastTimestamp = link.targetTimestamp
        engine.advance(by: dt)
        refresh()
        if engine.isFinished { pause() }
    }
}
