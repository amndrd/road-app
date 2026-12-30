import CoreMotion

/// Rotation de l'iPhone autour de la verticale : elle montre un virage avant le GPS. Rien n'est enregistré ni envoyé.
@MainActor
final class Gyroscope {
    private let manager = CMMotionManager()

    func start() {
        guard manager.isDeviceMotionAvailable, !manager.isDeviceMotionActive else { return }
        manager.deviceMotionUpdateInterval = 1.0 / 50
        manager.startDeviceMotionUpdates()
    }

    func stop() { manager.stopDeviceMotionUpdates() }

    /// En degrés par seconde, positif vers la droite, quelle que soit la façon dont le téléphone est posé.
    var rate: Double? {
        guard let motion = manager.deviceMotion else { return nil }
        let turn = motion.rotationRate, down = motion.gravity
        return (turn.x * down.x + turn.y * down.y + turn.z * down.z) * 180 / .pi
    }
}
