import CoreLocation

/// Transforme des positions espacées d'une seconde en mouvement continu.
/// La courbe respecte la direction et l'allure de chaque position, donc la voiture ne coupe pas les virages.
struct FixInterpolator {
    private var fixes: [PositionFix] = []

    mutating func add(_ fix: PositionFix) {
        if let last = fixes.last, fix.time <= last.time { return }
        fixes.append(fix)
        if fixes.count > 5 { fixes.removeFirst() }
    }

    func pose(at time: TimeInterval) -> CarPose? {
        guard let first = fixes.first, let last = fixes.last else { return nil }
        if time <= first.time { return CarPose(coordinate: first.coordinate, bearing: first.course) }
        guard time < last.time, let i = fixes.lastIndex(where: { $0.time <= time }) else {
            return CarPose(coordinate: last.coordinate, bearing: last.course)
        }
        let a = fixes[i], b = fixes[i + 1]
        let dt = b.time - a.time
        let t = (time - a.time) / dt
        let plane = LocalPlane(origin: a.coordinate)
        let end = plane.point(b.coordinate)
        // Avec un vrai GPS, l'allure annoncée dépasse parfois le chemin parcouru : sans limite, la courbe ferait une boucle.
        let limit = end.length * 3
        let m0 = PlanePoint.direction(bearing: a.course) * min(a.speed * dt, limit)
        let m1 = PlanePoint.direction(bearing: b.course) * min(b.speed * dt, limit)
        let t2 = t * t, t3 = t2 * t
        let p = m0 * (t3 - 2 * t2 + t) + end * (3 * t2 - 2 * t3) + m1 * (t3 - t2)
        return CarPose(coordinate: plane.coordinate(p),
                       bearing: Angle.normalized(a.course + Angle.delta(from: a.course, to: b.course) * t))
    }
}
