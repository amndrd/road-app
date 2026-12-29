import Foundation

/// Trajet simulé à allure tranquille : il ralentit avant les virages et s'arrête à l'arrivée.
/// Sera remplacé par le GPS réel, qui produira les mêmes `PositionFix`.
struct SimulatedDrive {
    private static let step = 1.0
    private static let lateralAcceleration = 1.8
    private static let acceleration = 1.2

    let path: RoutePath
    private let speeds: [Double]
    private let times: [Double]

    var duration: TimeInterval { times.last ?? 0 }

    /// L'allure vient de chaque portion du parcours : autoroute, bretelle ou rue.
    init(path: RoutePath) {
        self.path = path
        let count = max(Int((path.length / Self.step).rounded(.up)), 2)
        let ds = path.length / Double(count)

        var v = (0...count).map { i -> Double in
            let d = Double(i) * ds
            // Trois échelles : les courbes larges, et les angles de rue pris au pas.
            let limits = [2.0, 4.0, 8.0].map { reach -> Double in
                let turn = abs(Angle.delta(from: path.bearing(at: d - reach), to: path.bearing(at: d + reach))) * .pi / 180
                return sqrt(Self.lateralAcceleration * 2 * reach / max(turn, 0.001))
            }
            return min(path.step(at: d)?.cruise ?? 8, limits[0], limits[1], limits[2])
        }
        v[0] = 0
        v[count] = 0
        for i in 1...count { v[i] = min(v[i], sqrt(v[i - 1] * v[i - 1] + 2 * Self.acceleration * ds)) }
        for i in (0..<count).reversed() { v[i] = min(v[i], sqrt(v[i + 1] * v[i + 1] + 2 * Self.acceleration * ds)) }

        var t = [0.0]
        for i in 1...count { t.append(t[i - 1] + 2 * ds / (v[i] + v[i - 1])) }
        speeds = v
        times = t
    }

    func fix(at time: TimeInterval) -> PositionFix {
        let (distance, speed) = state(at: time)
        return PositionFix(time: time,
                           coordinate: path.plane.coordinate(path.point(at: distance)),
                           course: path.bearing(at: distance),
                           speed: speed)
    }

    private func state(at time: TimeInterval) -> (distance: Double, speed: Double) {
        guard time > 0 else { return (0, 0) }
        guard time < duration else { return (path.length, 0) }
        var low = 0
        var high = times.count - 1
        while high - low > 1 {
            let mid = (low + high) / 2
            if times[mid] <= time { low = mid } else { high = mid }
        }
        let ds = path.length / Double(times.count - 1)
        let dt = time - times[low]
        let a = (speeds[high] - speeds[low]) / (times[high] - times[low])
        return (Double(low) * ds + speeds[low] * dt + a * dt * dt / 2, speeds[low] + a * dt)
    }
}
