import Foundation

/// Largeur des petites rues, déduite de l'espace entre les façades.
///
/// La carte ne connaît le vrai bord des routes que sur certains axes. Ailleurs, elle dessine une largeur standard de quatre mètres,
/// sans les places de stationnement : la route paraît trop fine et le trottoir immense.
enum StreetWidth {
    struct Street {
        /// La carte coupe une rue en morceaux au bord de ses carrés : ils gardent le même numéro.
        var id: Double
        var points: [PlanePoint]
        /// Largeur de chaussée la plus grande qu'on accepte, selon l'importance de la rue.
        var widest: Double
    }

    struct Band {
        var points: [PlanePoint]
        /// D'un trottoir à l'autre, stationnement compris.
        var width: Double
        /// Surfaces à peindre. Leur largeur rejoint en douceur celle des rues voisines.
        var rings: [[PlanePoint]]
        /// Là où passe un tram : ces surfaces se glissent sous les rails et les marquages de la carte.
        var under: [[PlanePoint]] = []
    }

    private struct Sample { var place: PlanePoint, right: PlanePoint }
    /// Demi-largeurs à droite et à gauche de l'axe.
    private struct Half { var right: Double, left: Double }
    private struct Node: Hashable {
        var x: Int, y: Int
        init(_ p: PlanePoint) { (x, y) = (Int((p.x / 1.5).rounded()), Int((p.y / 1.5).rounded())) }
    }

    private static let sidewalk = 2.2, spacing = 4.0, reach = 16.0, taper = 14.0
    /// Moins large que ça, la rue dessinée par la carte suffit.
    private static let narrowest = 6.0
    /// Demi-largeur standard de la carte.
    private static let standard = 2.0

    /// `surfaces` : chaussées dessinées par la carte. Une vraie mesure donne au moins `narrowest` ; en dessous, c'est la largeur standard.
    /// `raised` : ponts, qu'il ne faut jamais recouvrir.
    static func bands(_ streets: [Street], walls: [(PlanePoint, PlanePoint)], surfaces: [[PlanePoint]] = [], raised: [[PlanePoint]] = [],
                      rails: [[PlanePoint]] = []) -> [Band] {
        let grid = Grid(walls), edges = Grid(surfaces.flatMap(sides)), bridges = Shapes(raised), roads = Shapes(surfaces)
        let streets = distinct(streets)
        let samples = streets.map { sampled($0.points) }

        var gaps: [Double: [Double]] = [:], counts: [Double: Int] = [:]
        for (street, samples) in zip(streets, samples) {
            counts[street.id, default: 0] += samples.count
            gaps[street.id, default: []] += samples.compactMap { sample in
                guard let a = grid.distance(from: sample.place, towards: sample.right, reach: reach),
                      let b = grid.distance(from: sample.place, towards: sample.right * -1, reach: reach) else { return nil }
                return min(a, b)
            }
        }
        func half(_ street: Street) -> Double? {
            // Sans façades des deux côtés, on ne devine rien : à la campagne, la route reste telle quelle.
            guard let found = gaps[street.id]?.sorted(), !found.isEmpty, Double(found.count) >= Double(counts[street.id] ?? 0) * 0.4 else { return nil }
            let width = min((found[found.count / 2] - sidewalk) * 2, street.widest)
            return width >= narrowest ? width / 2 : nil
        }
        // Avenue à deux chaussées, contre-allée : la carte les dessine bien, et élargir chaque sens les ferait se recouvrir.
        let traffic = Tracks(samples.flatMap { $0 }), tram = Tracks(rails.flatMap(sampled))
        let isDouble = byStreet(streets, samples) { traffic.run(beside: $0, from: 3.5, to: 16) }
        let hasTram = byStreet(streets, samples) { tram.run(beside: $0, from: 0, to: 9) }
        let halves = streets.map { isDouble.contains($0.id) ? nil : half($0) }

        /// Vrai bord de route connu de la carte à cet endroit.
        func detail(_ sample: Sample) -> Half? {
            guard let a = edges.distance(from: sample.place, towards: sample.right, reach: 30),
                  let b = edges.distance(from: sample.place, towards: sample.right * -1, reach: 30),
                  a + b >= narrowest, roads.contain(sample.place) else { return nil }
            return Half(right: a, left: b)
        }

        // Une seule décision par rue : la carte la connaît, ou non.
        let details = samples.map { $0.map(detail) }
        var known: [Double: Int] = [:]
        for (street, details) in zip(streets, details) { known[street.id, default: 0] += details.filter { $0 != nil }.count }

        let settled = streets.indices.map { steady(details[$0], isKnown: (known[streets[$0].id] ?? 0) * 2 > (counts[streets[$0].id] ?? 0)) }
        /// Demi-largeur vraiment dessinée au bout d'une rue, et si c'est la carte qui la dessine.
        func drawn(_ j: Int, at place: PlanePoint) -> (half: Double, byMap: Bool) {
            guard let half = halves[j] else { return (standard, true) }
            guard let i = samples[j].indices.min(by: { (samples[j][$0].place - place).length < (samples[j][$1].place - place).length }),
                  let edge = settled[j][i] else { return (half, false) }
            return (min((edge.right + edge.left) / 2, half * 1.3), true)
        }

        // Rues qui se touchent, avec leur direction en partant du carrefour.
        var nodes: [Node: [(street: Int, away: PlanePoint)]] = [:]
        for (i, all) in samples.enumerated() {
            guard let first = all.first, let last = all.last, all.count > 1 else { continue }
            nodes[Node(first.place), default: []].append((i, PlanePoint(x: -first.right.y, y: first.right.x)))
            nodes[Node(last.place), default: []].append((i, PlanePoint(x: last.right.y, y: -last.right.x)))
        }

        return streets.indices.flatMap { i -> [Band] in
            guard let half = halves[i], samples[i].count > 1 else { return [] }
            let all = samples[i], details = settled[i], isRaised = all.map { bridges.contain($0.place) }
            var bands: [Band] = [], start = 0
            while start < all.count {
                guard details[start] == nil, !isRaised[start] else { start += 1; continue }
                var end = start
                while end + 1 < all.count, details[end + 1] == nil, !isRaised[end + 1] { end += 1 }
                defer { start = end + 1 }
                var part = Array(all[start...end]), discs: [[PlanePoint]] = []
                var limits = [Half(right: half, left: half), Half(right: half, left: half)]
                for side in 0...1 {
                    let edge = side == 0 ? start : end, next = side == 0 ? start - 1 : end + 1
                    if all.indices.contains(next) {
                        // La carte détaillée prend le relais : on rejoint sa largeur, sans marche.
                        guard var known = details[next] else { continue }
                        // À un carrefour, le bord mesuré part dans la rue d'à côté.
                        known = Half(right: min(known.right, half * 1.3), left: min(known.left, half * 1.3))
                        limits[side] = known
                        part.insert(all[next], at: side == 0 ? 0 : part.count)
                    } else {
                        let place = all[edge].place, away = side == 0 ? PlanePoint(x: -all[edge].right.y, y: all[edge].right.x)
                                                                      : PlanePoint(x: all[edge].right.y, y: -all[edge].right.x)
                        let others = (nodes[Node(place)] ?? []).filter { $0.street != i }
                        let passing = streets.indices.filter { j in
                            streets[j].id != streets[i].id && samples[j].contains { ($0.place - place).length < spacing }
                        }
                        // La rue continue sous un autre numéro : les deux largeurs se rejoignent à mi-chemin.
                        let ahead = others.min { $0.away.x * away.x + $0.away.y * away.y < $1.away.x * away.x + $1.away.y * away.y }
                        if let ahead, ahead.away.x * away.x + ahead.away.y * away.y < -0.6 {
                            let other = drawn(ahead.street, at: place), end = other.byMap ? other.half : (half + other.half) / 2
                            limits[side] = Half(right: end, left: end)
                        }
                        // Elle débouche sur des rues restées fines : elle se resserre avant de les rejoindre.
                        let widest = passing.map { drawn($0, at: place).half }.max() ?? half
                        if widest == standard { limits[side] = Half(right: 2.6, left: 2.6) }
                        // Même rue, coupée par le bord d'un carré de carte : l'autre morceau rejoint déjà la carte ici.
                        for j in streets.indices where j != i && streets[j].id == streets[i].id {
                            let near = samples[j].indices.filter { (samples[j][$0].place - place).length < spacing * 2.5 }
                            guard let edge = near.lazy.compactMap({ settled[j][$0] }).first else { continue }
                            let width = min((edge.right + edge.left) / 2, half * 1.3)
                            limits[side] = Half(right: width, left: width)
                        }
                        // Un rond ferme l'angle entre deux rues, sans dépasser de la plus large.
                        discs.append(disc(place, radius: min(limits[side].right, widest)))
                    }
                }
                guard part.count > 1 else { continue }
                // Au passage d'un tram, la surface visible s'interrompt et celle du dessous prend le relais, de la même couleur.
                let onRails = hasTram.contains(streets[i].id), isClear = part.map { !onRails && !tram.pass(near: $0.place, within: half + 2) }
                let whole = strip(part, half: half, limits: limits, keep: part.map { _ in true }) + discs
                bands.append(Band(points: part.map(\.place), width: half * 2,
                                  rings: strip(part, half: half, limits: limits, keep: isClear)
                                      + discs.filter { !onRails && !$0.contains { tram.pass(near: $0, within: 2) } },
                                  under: isClear.contains(false) ? whole : []))
            }
            return bands
        }
    }

    /// De loin, la carte envoie des copies simplifiées des rues, sans identifiant (0).
    /// On les retire là où la vraie rue est connue ; les autres sont jugées une par une, pas comme une seule rue.
    private static func distinct(_ streets: [Street]) -> [Street] {
        var result = streets.filter { $0.id != 0 }
        let known = Tracks(result.flatMap { sampled($0.points) })
        var next = -1.0
        for street in streets where street.id == 0 {
            let samples = sampled(street.points)
            let isCopy = samples.map { known.run(beside: $0, from: 0, to: 4) }
            func add(_ points: [PlanePoint]) {
                result.append(Street(id: next, points: points, widest: street.widest))
                next -= 1
            }
            guard isCopy.contains(true) else { add(street.points); continue }
            for run in samples.indices.split(whereSeparator: { isCopy[$0] }) where run.count > 3 {
                add(run.map { samples[$0].place })
            }
        }
        return result
    }

    /// Rues dont plus d'un tiers répond à la condition.
    private static func byStreet(_ streets: [Street], _ samples: [[Sample]], _ test: (Sample) -> Bool) -> Set<Double> {
        var found: [Double: (yes: Int, all: Int)] = [:]
        for (street, samples) in zip(streets, samples) {
            found[street.id, default: (0, 0)].yes += samples.filter(test).count
            found[street.id, default: (0, 0)].all += samples.count
        }
        return Set(found.filter { $0.value.yes * 3 > $0.value.all }.keys)
    }

    /// La carte détaillée a de petits trous, et déborde dans les rues voisines aux carrefours.
    /// On ne change d'avis en cours de rue que pour une longue portion, sinon le sol alterne sans raison.
    private static func steady(_ details: [Half?], isKnown: Bool) -> [Half?] {
        var result = details, start = 0
        while start < details.count {
            var end = start
            while end + 1 < details.count, (details[end + 1] == nil) == (details[start] == nil) { end += 1 }
            defer { start = end + 1 }
            guard end - start + 1 < 10 else { continue }
            if details[start] == nil, isKnown {
                let near = (start > 0 ? details[start - 1] : nil) ?? (end + 1 < details.count ? details[end + 1] : nil)
                for i in start...end { result[i] = near ?? Half(right: narrowest / 2, left: narrowest / 2) }
            } else if details[start] != nil, !isKnown {
                for i in start...end { result[i] = nil }
            }
        }
        return result
    }

    /// Ruban le long de la rue, dont la largeur passe en douceur d'un bout à l'autre.
    private static func strip(_ part: [Sample], half: Double, limits: [Half], keep: [Bool]) -> [[PlanePoint]] {
        var distances = [0.0]
        for (a, b) in zip(part, part.dropFirst()) { distances.append(distances.last! + (b.place - a.place).length) }
        let length = distances.last!, reach = max(min(taper, length / 2), 0.1)
        func weight(_ distance: Double) -> Double { let t = min(distance / reach, 1); return 1 - t * t * (3 - 2 * t) }
        func width(_ side: KeyPath<Half, Double>, _ d: Double) -> Double {
            half + (limits[0][keyPath: side] - half) * weight(d) + (limits[1][keyPath: side] - half) * weight(length - d)
        }
        let right = zip(part, distances).map { $0.place + $0.right * width(\.right, $1) }
        let left = zip(part, distances).map { $0.place - $0.right * width(\.left, $1) }
        return part.indices.split { !keep[$0] }.filter { $0.count > 1 }.map { Array(right[$0]) + left[$0].reversed() }
    }

    private static func disc(_ center: PlanePoint, radius: Double) -> [PlanePoint] {
        (0..<24).map { center + PlanePoint.direction(bearing: Double($0) * 15) * radius }
    }

    private static func sides(_ ring: [PlanePoint]) -> [(PlanePoint, PlanePoint)] { ring.indices.map { (ring[$0], ring[($0 + 1) % ring.count]) } }

    private static func sampled(_ points: [PlanePoint]) -> [Sample] {
        var places: [PlanePoint] = []
        for (a, b) in zip(points, points.dropFirst()) {
            let side = b - a, length = side.length
            guard length > 0.3 else { continue }
            let steps = max(Int(length / spacing), 1)
            for i in 0..<steps { places.append(a + side * (Double(i) / Double(steps))) }
        }
        guard let last = points.last, !places.isEmpty else { return [] }
        places.append(last)
        // La direction tient compte des deux côtés du point : les virages restent lisses.
        return places.indices.map { i in
            let way = places[min(i + 1, places.count - 1)] - places[max(i - 1, 0)], length = max(way.length, 0.01)
            return Sample(place: places[i], right: PlanePoint(x: way.y / length, y: -way.x / length))
        }
    }

    /// Voies rangées par cases, pour savoir si l'une longe l'autre.
    private struct Tracks {
        private var cells: [SIMD2<Int32>: [Sample]] = [:]
        private static func cell(_ p: PlanePoint) -> SIMD2<Int32> { .init(Int32((p.x / 16).rounded(.down)), Int32((p.y / 16).rounded(.down))) }

        init(_ samples: [Sample]) { for sample in samples { cells[Self.cell(sample.place), default: []].append(sample) } }

        /// Une voie passe à moins de cette distance (16 m au plus), dans n'importe quel sens.
        func pass(near p: PlanePoint, within distance: Double) -> Bool {
            let c = Self.cell(p)
            return (-1...1).contains { x in (-1...1).contains { y in
                (cells[c &+ .init(Int32(x), Int32(y))] ?? []).contains { ($0.place - p).length < distance }
            } }
        }

        /// Une voie parallèle passe à côté, à cette distance.
        func run(beside sample: Sample, from near: Double, to far: Double) -> Bool {
            let c = Self.cell(sample.place), right = sample.right
            for x in -1...1 { for y in -1...1 {
                for other in cells[c &+ .init(Int32(x), Int32(y))] ?? [] {
                    let gap = other.place - sample.place, aside = abs(gap.x * right.x + gap.y * right.y), along = abs(gap.x * right.y - gap.y * right.x)
                    if near...far ~= aside, along < StreetWidth.spacing, abs(other.right.x * right.x + other.right.y * right.y) > 0.96 { return true }
                }
            } }
            return false
        }
    }

    /// Contours avec leur boîte, pour écarter vite ceux qui sont loin.
    private struct Shapes {
        private let all: [(box: Outline.Box, ring: [PlanePoint])]
        init(_ rings: [[PlanePoint]]) { all = rings.filter { $0.count > 2 }.map { (.init(around: $0), $0) } }
        func contain(_ p: PlanePoint) -> Bool { all.contains { $0.box.contains(p) && Outline.contains(p, $0.ring) } }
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
