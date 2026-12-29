import Foundation

/// Surfaces de routes lues sur la carte, avec leur hauteur au-dessus du sol.
struct RoadSurfaces {
    /// Hauteurs relevées le long d'une route, dans l'ordre.
    struct Curve {
        var points: [(index: Int, position: PlanePoint, height: Double)] = []
        var fixedHeight: Double?

        func height(at p: PlanePoint) -> Double {
            if let fixedHeight { return fixedHeight }
            guard var best = points.first?.height else { return 0 }
            var gap = Double.infinity
            for (a, b) in zip(points, points.dropFirst()) {
                let ab = b.position - a.position, ap = p - a.position
                let square = ab.x * ab.x + ab.y * ab.y
                let t = square > 0 ? min(max((ap.x * ab.x + ap.y * ab.y) / square, 0), 1) : 0
                let distance = (ap - ab * t).length
                if distance < gap { gap = distance; best = a.height + (b.height - a.height) * t }
            }
            return best
        }
    }

    struct Surface {
        let rings: [[PlanePoint]]
        let curve: Int?
        private let low: PlanePoint
        private let high: PlanePoint

        init(rings: [[PlanePoint]], curve: Int?) {
            self.rings = rings
            self.curve = curve
            let all = rings.first ?? []
            low = PlanePoint(x: all.map(\.x).min() ?? 0, y: all.map(\.y).min() ?? 0)
            high = PlanePoint(x: all.map(\.x).max() ?? 0, y: all.map(\.y).max() ?? 0)
        }

        func contains(_ p: PlanePoint) -> Bool {
            guard p.x >= low.x, p.x <= high.x, p.y >= low.y, p.y <= high.y else { return false }
            var inside = false
            for ring in rings {
                for (a, b) in zip(ring, ring.dropFirst()) where (a.y > p.y) != (b.y > p.y) {
                    if p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x { inside.toggle() }
                }
            }
            return inside
        }
    }

    var surfaces: [Surface] = []
    var curves: [Int: Curve] = [:]

    func height(of surface: Surface, at p: PlanePoint) -> Double {
        surface.curve.flatMap { curves[$0] }?.height(at: p) ?? 0
    }

    /// Hauteurs de toutes les routes superposées en ce point, de bas en haut.
    func heights(at p: PlanePoint) -> [Double] {
        let all = surfaces.filter { $0.contains(p) }.map { surface in
            height(of: surface, at: p)
        }
        var levels: [Double] = []
        for height in all.sorted() where height - (levels.last ?? -.infinity) > 0.5 { levels.append(height) }
        return levels
    }
}

/// Hauteur de l'itinéraire. Là où plusieurs routes se superposent, on garde celle qui monte ou descend
/// le moins : un pont qui passe au-dessus ne dure que quelques mètres.
struct RouteHeights {
    static let spacing = 4.0
    private(set) var samples: [Int: Double] = [:]
    /// Endroits où une autre route passe au-dessus.
    private var covered: Set<Int> = []

    mutating func update(from start: Double, to end: Double, path: RoutePath, surfaces: RoadSurfaces) {
        let first = max(Int(start / Self.spacing), 0), last = Int(min(end, path.length) / Self.spacing)
        guard first <= last else { return }
        // On saute les trous des données : la hauteur y sera interpolée.
        let known = (first...last).compactMap { i -> (index: Int, heights: [Double])? in
            let heights = surfaces.heights(at: path.point(at: Double(i) * Self.spacing))
            return heights.isEmpty ? nil : (i, heights)
        }
        guard let opening = known.first else { return }

        let before = samples[opening.index]
        var costs = opening.heights.map { height in before.map { abs($0 - height) } ?? 0 }
        var origins: [[Int]] = []
        for (a, b) in zip(known, known.dropFirst()) {
            var next: [Double] = [], origin: [Int] = []
            for height in b.heights {
                let options = a.heights.indices.map { costs[$0] + abs(a.heights[$0] - height) }
                let best = options.indices.min { options[$0] < options[$1] } ?? 0
                next.append(options[best])
                origin.append(best)
            }
            costs = next
            origins.append(origin)
        }
        var choice = costs.indices.min { costs[$0] < costs[$1] } ?? 0
        for k in known.indices.reversed() {
            samples[known[k].index] = known[k].heights[choice]
            if choice < known[k].heights.count - 1 { covered.insert(known[k].index) } else { covered.remove(known[k].index) }
            if k > 0 { choice = origins[k - 1][choice] }
        }
        for (a, b) in zip(known, known.dropFirst()) where b.index - a.index > 1 {
            let from = samples[a.index] ?? 0, to = samples[b.index] ?? 0
            for i in (a.index + 1)..<b.index {
                samples[i] = from + (to - from) * Double(i - a.index) / Double(b.index - a.index)
            }
        }
    }

    func isCovered(at distance: Double) -> Bool { covered.contains(Int((max(distance, 0) / Self.spacing).rounded())) }

    func height(at distance: Double) -> Double {
        let x = max(distance, 0) / Self.spacing
        let i = Int(x)
        let a = samples[i] ?? samples[i + 1] ?? 0
        return a + ((samples[i + 1] ?? a) - a) * (x - Double(i))
    }

    /// Les seuls points où la pente change, pour décrire le profil avec peu de valeurs.
    func profile(from start: Double, to end: Double) -> [(distance: Double, height: Double)] {
        let first = Int(max(start, 0) / Self.spacing), last = max(Int(end / Self.spacing), first + 1)
        let all = (first...last).map { (distance: Double($0) * Self.spacing, height: height(at: Double($0) * Self.spacing)) }
        var kept = [all[0]]
        var anchor = 0
        for i in 1..<all.count {
            let isLast = i == all.count - 1
            let slope = (all[min(i + 1, all.count - 1)].height - all[anchor].height) / Double(min(i + 1, all.count - 1) - anchor)
            let drift = isLast ? 0 : (anchor + 1...i).map { abs(all[anchor].height + slope * Double($0 - anchor) - all[$0].height) }.max() ?? 0
            if isLast || drift > 0.15 { kept.append(all[i]); anchor = i }
        }
        return kept
    }
}
