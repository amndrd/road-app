import Foundation

/// Largeur des petites rues, déduite de l'espace entre les façades.
///
/// La carte ne connaît le vrai bord des routes que sur certains axes. Ailleurs, elle dessine une largeur standard de quatre mètres,
/// sans les places de stationnement : la route paraît trop fine et le trottoir immense.
enum StreetWidth {
    struct Street {
        var points: [PlanePoint]
        /// Largeur de chaussée la plus grande qu'on accepte, selon l'importance de la rue.
        var widest: Double
        var isOneWay: Bool
    }

    struct Band {
        var points: [PlanePoint]
        /// D'un trottoir à l'autre, stationnement compris.
        var width: Double
        /// Partie où l'on roule.
        var driven: Double
    }

    private static let sidewalk = 2.2, parking = 2.0, spacing = 8.0, reach = 16.0
    /// Moins large que ça, la rue dessinée par la carte suffit.
    private static let narrowest = 6.0

    /// `surfaces` : chaussées dessinées par la carte. Une vraie mesure donne au moins `narrowest` ; en dessous, c'est la largeur standard.
    static func bands(_ streets: [Street], walls: [(PlanePoint, PlanePoint)], surfaces: [[PlanePoint]] = []) -> [Band] {
        let grid = Grid(walls), edges = Grid(surfaces.flatMap { ring in ring.indices.map { (ring[$0], ring[($0 + 1) % ring.count]) } })
        func isDetailed(_ place: PlanePoint, _ right: PlanePoint) -> Bool {
            guard let a = edges.distance(from: place, towards: right, reach: 40), let b = edges.distance(from: place, towards: right * -1, reach: 40),
                  a + b >= narrowest else { return false }
            return surfaces.contains { $0.count > 2 && Outline.contains(place, $0) }
        }
        return streets.flatMap { street -> [Band] in
            let samples = sampled(street.points)
            // On coupe la rue là où la carte détaillée prend le relais.
            let parts = samples.split { isDetailed($0.place, $0.right) }.map(Array.init).filter { $0.count > 1 }
            return parts.compactMap { part in
                let gaps = part.compactMap { sample -> Double? in
                    guard let a = grid.distance(from: sample.place, towards: sample.right, reach: reach),
                          let b = grid.distance(from: sample.place, towards: sample.right * -1, reach: reach) else { return nil }
                    return min(a, b)
                }.sorted()
                // Sans façades des deux côtés, on ne devine rien : à la campagne, la route reste telle quelle.
                guard Double(gaps.count) >= Double(part.count) * 0.4, let half = gaps.isEmpty ? nil : gaps[gaps.count / 2] else { return nil }
                let width = min((half - sidewalk) * 2, street.widest)
                guard width >= narrowest else { return nil }
                // Du stationnement d'un côté, ou des deux s'il reste la place de rouler.
                let lane = street.isOneWay ? 3.4 : 5.0, sides = width - 2 * parking >= lane ? 2.0 : 0
                return Band(points: part.map(\.place), width: width, driven: width - sides * parking)
            }
        }
    }

    private static func sampled(_ points: [PlanePoint]) -> [(place: PlanePoint, right: PlanePoint)] {
        var all: [(PlanePoint, PlanePoint)] = []
        for (a, b) in zip(points, points.dropFirst()) {
            let side = b - a, length = side.length
            guard length > 0.5 else { continue }
            let along = side * (1 / length), steps = max(Int(length / spacing), 1)
            for i in 0..<steps { all.append((a + side * (Double(i) / Double(steps)), PlanePoint(x: along.y, y: -along.x))) }
            if b == points.last { all.append((b, PlanePoint(x: along.y, y: -along.x))) }
        }
        return all
    }

    /// Murs rangés par cases, pour trouver vite le plus proche.
    private struct Grid {
        private var cells: [SIMD2<Int32>: [(PlanePoint, PlanePoint)]] = [:]
        private static let size = 16.0

        init(_ walls: [(PlanePoint, PlanePoint)]) {
            for wall in walls {
                let low = Self.cell(.init(x: min(wall.0.x, wall.1.x), y: min(wall.0.y, wall.1.y)))
                let high = Self.cell(.init(x: max(wall.0.x, wall.1.x), y: max(wall.0.y, wall.1.y)))
                for x in low.x...high.x { for y in low.y...high.y { cells[.init(x, y), default: []].append(wall) } }
            }
        }

        private static func cell(_ p: PlanePoint) -> SIMD2<Int32> { .init(Int32((p.x / size).rounded(.down)), Int32((p.y / size).rounded(.down))) }

        func distance(from p: PlanePoint, towards way: PlanePoint, reach: Double) -> Double? {
            let a = Self.cell(p), b = Self.cell(p + way * reach)
            var best: Double?
            for x in min(a.x, b.x)...max(a.x, b.x) {
                for y in min(a.y, b.y)...max(a.y, b.y) {
                    for wall in cells[.init(x, y)] ?? [] {
                        let d = wall.1 - wall.0, e = wall.0 - p, cross = way.x * d.y - way.y * d.x
                        guard abs(cross) > 1e-9 else { continue }
                        let u = (e.x * d.y - e.y * d.x) / cross, v = (e.x * way.y - e.y * way.x) / cross
                        if u > 0, u < reach, v >= 0, v <= 1, u < best ?? .infinity { best = u }
                    }
                }
            }
            return best
        }
    }
}
