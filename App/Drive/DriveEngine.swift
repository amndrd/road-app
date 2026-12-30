import Foundation

/// Fait avancer le trajet image par image. Ne connaît ni la carte ni l'interface.
struct DriveEngine {
    struct Frame {
        var car: CarPose
        var cameraBearing: Double
        /// Distance parcourue sur l'itinéraire, en mètres.
        var distance: Double
        /// Rue où l'on roule, vide si elle est inconnue.
        var street: String
    }

    /// Retard d'affichage : il faut connaître la position suivante pour interpoler.
    private static let displayDelay = 1.0
    /// Temps de réponse de la caméra : assez lent pour voir la voiture de profil dans les virages.
    private static let cameraResponse = 1.3

    private let drive: SimulatedDrive
    private var interpolator = FixInterpolator()
    private var clock = 0.0
    private var nextFix = 1.0
    private(set) var frame: Frame

    var isFinished: Bool { clock >= drive.duration + Self.displayDelay }

    init(drive: SimulatedDrive) {
        self.drive = drive
        let start = drive.fix(at: 0)
        interpolator.add(start)
        frame = Frame(car: CarPose(coordinate: start.coordinate, bearing: start.course),
                      cameraBearing: start.course,
                      distance: 0,
                      street: drive.path.step(at: 0)?.street ?? "")
    }

    mutating func advance(by dt: TimeInterval) {
        clock += dt
        while nextFix <= clock {
            interpolator.add(drive.fix(at: nextFix))
            nextFix += 1
        }
        guard let car = interpolator.pose(at: clock - Self.displayDelay) else { return }
        frame.distance = drive.path.distance(nearest: drive.path.plane.point(car.coordinate), from: frame.distance)
        frame.street = drive.path.step(at: frame.distance)?.street ?? ""
        let gain = 1 - exp(-dt / Self.cameraResponse)
        frame.car = car
        frame.cameraBearing = Angle.normalized(
            frame.cameraBearing + Angle.delta(from: frame.cameraBearing, to: car.bearing) * gain)
    }
}
