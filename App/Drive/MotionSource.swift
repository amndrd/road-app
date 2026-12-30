import CoreMotion

/// Mouvements de l'iPhone : sa rotation montre un virage avant le GPS, et l'activité dit si l'on marche ou si l'on roule.
/// Rien n'est enregistré ni envoyé.
@MainActor
final class MotionSource {
    private let manager = CMMotionManager()
    private let activities = CMMotionActivityManager()
    /// Vide si l'iPhone ne sait pas, ou si l'utilisateur a refusé : on se fie alors à l'allure.
    private(set) var activity: LiveDrive.Activity?

    func start() {
        if CMMotionActivityManager.isActivityAvailable() {
            activities.startActivityUpdates(to: .main) { [weak self] found in
                guard let found, found.confidence != .low else { return }
                MainActor.assumeIsolated {
                    self?.activity = found.automotive ? .inVehicle : found.walking || found.running ? .onFoot : nil
                }
            }
        }
        guard manager.isDeviceMotionAvailable, !manager.isDeviceMotionActive else { return }
        manager.deviceMotionUpdateInterval = 1.0 / 50
        manager.startDeviceMotionUpdates()
    }

    func stop() {
        manager.stopDeviceMotionUpdates()
        activities.stopActivityUpdates()
        activity = nil
    }

    /// En degrés par seconde, positif vers la droite, quelle que soit la façon dont le téléphone est posé.
    var rate: Double? {
        guard let motion = manager.deviceMotion else { return nil }
        let turn = motion.rotationRate, down = motion.gravity
        return (turn.x * down.x + turn.y * down.y + turn.z * down.z) * 180 / .pi
    }
}
