import Foundation

/// Bandes de circulation dessinées sur la carte, pour poser la voiture dans la bonne et pas sur la ligne centrale.
struct LaneMap {
    /// Lignes peintes et bords de trottoir.
    var lines: [[PlanePoint]] = []
    /// Contours de la chaussée.
    var surfaces: [[PlanePoint]] = []

    private static let reach = 20.0
    private static let widths = 2.5...5.5
    /// Jusqu'où croire les lignes peintes quand le bord de la chaussée est inconnu.
    private static let unsure = 9.0

    /// Position de la bande la plus plausible, en mètres vers la droite de `center`. Rien si la carte ne le dit pas.
    /// `measured` : position en travers d'après le GPS ; `current` : bande actuelle.
    func offset(at center: PlanePoint, right: PlanePoint, isOneWay: Bool, drivesOnLeft: Bool, measured: Double, current: Double?) -> Double? {
        // Deux morceaux de chaussée se touchent ou se recouvrent : leur limite commune n'est pas un vrai bord.
        let edges = crossings(surfaces, center, right, minimumAngle: 0.5).filter { x in
            !isRoad(center + right * (x - 0.3)) || !isRoad(center + right * (x + 0.3))
        }
        // La portion de chaussée où passe la rue. Un bord manque parfois : les lignes peintes suffisent alors.
        let from = edges.last { $0 < 0.5 }, to = edges.first { $0 > max((from ?? 0) + 2, 0) }
        let low = from ?? -Self.unsure, high = to ?? Self.unsure
        let painted = crossings(lines, center, right, minimumAngle: 0.9).filter { $0 > low + 0.7 && $0 < high - 0.7 }
        let marks = ([from].compactMap { $0 } + painted + [to].compactMap { $0 })
            .reduce(into: [Double]()) { kept, x in if kept.last.map({ x - $0 > 0.7 }) ?? true { kept.append(x) } }
        let side = drivesOnLeft ? -1.0 : 1.0
        var lanes: [Double] = []
        for (a, b) in zip(marks, marks.dropFirst()) where isRoad(center + right * ((a + b) / 2)) {
            let middle = (a + b) / 2, half = (b - a) / 2
            if Self.widths.contains(b - a) {
                if isOneWay || middle * side > 0.8 { lanes.append(middle) }
            } else if b - a > Self.widths.upperBound, a < 0.5, b > -0.5 {
                // Rien de peint : là où le GPS nous voit, mais du bon côté et sans mordre sur le trottoir.
                let start = isOneWay ? -half : 0, room = half - start
                let wish = min(max((measured - middle) * side, start + 1.75), half - 1.75)
                lanes.append(middle + side * min(room < 3.5 ? start + room / 2 : wish, max(half - 2.5, 0)))
            }
        }
        // On ne change de bande que si la mesure le dit nettement.
        let best = lanes.min { cost($0, measured, current) < cost($1, measured, current) }
        // Trop loin de la mesure : ce sont les bandes d'une autre rue.
        return best.flatMap { abs($0 - measured) < 5 ? $0 : nil }
    }

    private func cost(_ lane: Double, _ measured: Double, _ current: Double?) -> Double {
        abs(lane - measured) - (current.map { abs($0 - lane) < 1.2 } == true ? 1 : 0)
    }

    private func isRoad(_ p: PlanePoint) -> Bool {
        surfaces.contains { ring in
            var isInside = false
            for (a, b) in zip(ring, ring.dropFirst()) where (a.y > p.y) != (b.y > p.y) {
                if p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x { isInside.toggle() }
            }
            return isInside
        }
    }

    /// Où ces lignes coupent la rue en travers, de gauche à droite.
    private func crossings(_ shapes: [[PlanePoint]], _ center: PlanePoint, _ right: PlanePoint, minimumAngle: Double) -> [Double] {
        var found: [Double] = []
        for shape in shapes {
            for (a, b) in zip(shape, shape.dropFirst()) {
                guard min(a.x, b.x) - Self.reach < center.x, max(a.x, b.x) + Self.reach > center.x,
                      min(a.y, b.y) - Self.reach < center.y, max(a.y, b.y) + Self.reach > center.y else { continue }
                // Repère de la rue : `u` vers la droite, `v` dans le sens de la marche.
                let p = a - center, q = b - center
                let u0 = p.x * right.x + p.y * right.y, u1 = q.x * right.x + q.y * right.y
                let v0 = p.y * right.x - p.x * right.y, v1 = q.y * right.x - q.x * right.y
                guard (v0 > 0) != (v1 > 0), abs(v1 - v0) > minimumAngle * (b - a).length else { continue }
                let u = u0 + (u1 - u0) * v0 / (v0 - v1)
                if abs(u) < Self.reach { found.append(u) }
            }
        }
        return found.sorted()
    }
}
