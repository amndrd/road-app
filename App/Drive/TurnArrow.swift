import CoreLocation

/// Flèche posée sur la route à une manœuvre, dessinée à l'échelle réelle.
struct TurnArrow {
    /// Distance où commence la flèche : elle disparaît quand la voiture l'atteint.
    let start: Double
    let outline: [CLLocationCoordinate2D]

    private static let halfWidth = 1.7
    private static let headHalfWidth = 4.0
    private static let headLength = 7.5

    init?(step: RouteStep, path: RoutePath) {
        guard step.turn != .straight, step.turn != .arrival else { return nil }
        let first = max(step.distance - 20, 0)
        let tip = min(step.distance + 22, path.length)
        let neck = tip - Self.headLength
        guard neck - first > 5 else { return nil }
        start = first

        var left: [PlanePoint] = [], right: [PlanePoint] = []
        let count = Int((neck - first) / 1.5)
        for i in 0...count {
            let d = first + (neck - first) * Double(i) / Double(count)
            let side = PlanePoint.direction(bearing: path.bearing(at: d) + 90) * Self.halfWidth
            left.append(path.point(at: d) - side)
            right.append(path.point(at: d) + side)
        }
        let wing = PlanePoint.direction(bearing: path.bearing(at: neck) + 90) * Self.headHalfWidth
        let head = [path.point(at: neck) - wing, path.point(at: tip), path.point(at: neck) + wing]
        let ring = left + head + right.reversed()
        outline = (ring + [ring[0]]).map(path.plane.coordinate)
    }
}
