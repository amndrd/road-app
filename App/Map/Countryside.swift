import Foundation

/// Campagne et bords de grandes routes. La carte y laisse des trous entre un champ et une bretelle : sans rien dessous,
/// c'est la couleur des trottoirs qui ressort. On y met de l'herbe, et des arbres dans les bois et au bord des champs.
struct Countryside {
    struct Cell: Hashable {
        var x: Int, y: Int
        init(x: Int, y: Int) { (self.x, self.y) = (x, y) }
        init(_ p: PlanePoint, _ size: Double) { (x, y) = (Int((p.x / size).rounded(.down)), Int((p.y / size).rounded(.down))) }
    }

    /// Côté d'une case, en mètres.
    static let step = 25.0
    /// Part du sol bâtie, sur 550 m de côté, au-delà de laquelle on est en ville.
    private static let densest = 0.05
    /// Distance gardée autour d'un bâtiment : c'est le domaine des pavés et des jardins.
    private static let margin = 30.0

    /// Cases en herbe.
    private(set) var grass: Set<Cell> = []

    /// `isKnown` : vrai là où la carte a déjà donné ses rues. Ailleurs, l'absence de maison ne prouve rien.
    /// `fields` : champs et bois. Le sol qui les borde est de l'herbe, même près d'un village.
    /// `closed` : aéroports et autres sols qui ne sont jamais de l'herbe. `works` : zones d'activité, en herbe seulement
    /// au bord d'un champ ou d'une grande route, car la carte y range parfois des terrains vides.
    mutating func update(buildings: [CityBuilding], highways: [[PlanePoint]], fields: [[PlanePoint]] = [], closed: [[PlanePoint]], works: [[PlanePoint]] = [], isKnown: (PlanePoint) -> Bool,
                         around place: PlanePoint, radius: Double = 1600) {
        let near = buildings.filter { ($0.center - place).length < radius + 400 }
        var built: [Cell: Double] = [:], taken: Set<Cell> = []
        for one in near {
            built[Cell(one.center, 50), default: 0] += one.area
            let box = Outline.Box(around: one.pieces.flatMap(\.outline)).widened(by: Self.margin), a = Cell(box.low, Self.step), b = Cell(box.high, Self.step)
            for x in a.x...b.x { for y in a.y...b.y { taken.insert(Cell(x: x, y: y)) } }
        }
        var verge: Set<Cell> = []
        for (line, reach) in highways.map({ ($0, 2) }) + fields.map({ ($0 + $0.prefix(1), 1) }) {
            for (a, b) in zip(line, line.dropFirst()) where (a - place).length < radius + 400 {
                let count = max(Int((b - a).length / 12), 1)
                for i in 0...count {
                    let c = Cell(a + (b - a) * (Double(i) / Double(count)), Self.step)
                    for x in -reach...reach { for y in -reach...reach { verge.insert(Cell(x: c.x + x, y: c.y + y)) } }
                }
            }
        }
        // Surface bâtie autour de chaque bloc de 50 m.
        let middle = Cell(place, 50), reach = Int(radius / 50) + 1, side = 2 * reach + 12
        var sums = [Double](repeating: 0, count: (side + 1) * (side + 1))
        for y in 0..<side {
            for x in 0..<side {
                sums[(y + 1) * (side + 1) + x + 1] = (built[Cell(x: middle.x - reach - 6 + x, y: middle.y - reach - 6 + y)] ?? 0)
                    + sums[y * (side + 1) + x + 1] + sums[(y + 1) * (side + 1) + x] - sums[y * (side + 1) + x]
            }
        }
        func share(_ p: PlanePoint) -> Double {
            let c = Cell(p, 50), x = c.x - middle.x + reach + 6, y = c.y - middle.y + reach + 6
            let x0 = min(max(x - 5, 0), side), x1 = min(max(x + 6, 0), side), y0 = min(max(y - 5, 0), side), y1 = min(max(y + 6, 0), side)
            return (sums[y1 * (side + 1) + x1] - sums[y0 * (side + 1) + x1] - sums[y1 * (side + 1) + x0] + sums[y0 * (side + 1) + x0]) / (550 * 550)
        }
        func finder(_ rings: [[PlanePoint]]) -> (PlanePoint) -> Bool {
            let all = rings.filter { $0.count > 2 }.map { (ring: $0, box: Outline.Box(around: $0)) }
            return { p in all.contains { $0.box.contains(p) && Outline.contains(p, $0.ring) } }
        }
        let isClosed = finder(closed), isWork = finder(works)
        let center = Cell(place, Self.step), n = Int(radius / Self.step)
        for x in center.x - n...center.x + n {
            for y in center.y - n...center.y + n {
                let cell = Cell(x: x, y: y), p = PlanePoint(x: (Double(x) + 0.5) * Self.step, y: (Double(y) + 0.5) * Self.step)
                guard (p - place).length < radius, isKnown(p) else { continue }
                let isGrass = !taken.contains(cell) && (verge.contains(cell) || share(p) < Self.densest && !isWork(p)) && !isClosed(p)
                if isGrass { grass.insert(cell) } else { grass.remove(cell) }
            }
        }
        grass = grass.filter { (PlanePoint(x: Double($0.x) * Self.step, y: Double($0.y) * Self.step) - place).length < 3200 }
    }

    // MARK: Contours

    /// Bords de l'herbe, arrondis : chaque contour extérieur suivi de ses trous.
    func outlines() -> [[[PlanePoint]]] { Self.contours(of: grass, step: Self.step, smallest: 4000, hole: 300) }

    /// `smallest` : surface en dessous de laquelle une tache isolée aurait l'air d'une erreur ; `hole` : pareil pour un trou.
    static func contours(of grass: Set<Cell>, step: Double, smallest: Double, hole least: Double, tolerance: Double = 0) -> [[[PlanePoint]]] {
        // Chaque côté entre herbe et autre chose, parcouru avec l'herbe à gauche.
        var next: [Cell: [Cell]] = [:]
        func add(_ a: (Int, Int), _ b: (Int, Int)) { next[Cell(x: a.0, y: a.1), default: []].append(Cell(x: b.0, y: b.1)) }
        for c in grass {
            let (x, y) = (c.x, c.y)
            if !grass.contains(Cell(x: x, y: y - 1)) { add((x, y), (x + 1, y)) }
            if !grass.contains(Cell(x: x + 1, y: y)) { add((x + 1, y), (x + 1, y + 1)) }
            if !grass.contains(Cell(x: x, y: y + 1)) { add((x + 1, y + 1), (x, y + 1)) }
            if !grass.contains(Cell(x: x - 1, y: y)) { add((x, y + 1), (x, y)) }
        }
        var outer: [[PlanePoint]] = [], holes: [[PlanePoint]] = []
        for start in next.keys.sorted(by: { ($0.x, $0.y) < ($1.x, $1.y) }) {
            while let first = next[start]?.popLast() {
                var ring = [start], at = first, from = start
                while at != start {
                    ring.append(at)
                    guard var options = next[at], !options.isEmpty else { break }
                    // Deux cases qui ne se touchent que par un coin restent séparées : on tourne toujours vers l'herbe.
                    let (dx, dy) = (at.x - from.x, at.y - from.y)
                    let turn = options.firstIndex { ($0.x - at.x, $0.y - at.y) == (-dy, dx) } ?? 0
                    from = at
                    at = options.remove(at: turn)
                    next[from] = options
                }
                let points = rounded(ring.map { PlanePoint(x: Double($0.x) * step, y: Double($0.y) * step) }, tolerance)
                guard points.count > 3 else { continue }
                if Outline.signedArea(points) > 0 { outer.append(points) } else { holes.append(points) }
            }
        }
        outer = outer.filter { Outline.area($0) > smallest }
        var shapes = outer.map { [$0] }
        let boxes = outer.map { Outline.Box(around: $0) }
        for hole in holes where Outline.area(hole) > least {
            let inside = hole[0]
            let owner = outer.indices.filter { boxes[$0].contains(inside) && Outline.contains(inside, outer[$0]) }.min { Outline.area(outer[$0]) < Outline.area(outer[$1]) }
            if let owner { shapes[owner].append(hole) }
        }
        return shapes
    }

    /// Coins coupés deux fois : les escaliers de la grille deviennent des courbes.
    private static func rounded(_ ring: [PlanePoint], _ tolerance: Double) -> [PlanePoint] {
        var ring = ring.indices.compactMap { i -> PlanePoint? in
            let a = ring[(i + ring.count - 1) % ring.count], b = ring[i], c = ring[(i + 1) % ring.count]
            return abs((b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x)) < 0.01 ? nil : b
        }
        if tolerance > 0, ring.count > 8 {
            let half = ring.count / 2
            ring = thinned(Array(ring[...half]), tolerance).dropLast() + thinned(Array(ring[half...]) + [ring[0]], tolerance).dropLast()
        }
        for _ in 0..<(tolerance > 0 ? 1 : 2) {
            ring = ring.indices.flatMap { i -> [PlanePoint] in
                let a = ring[i], b = ring[(i + 1) % ring.count]
                return [a + (b - a) * 0.25, a + (b - a) * 0.75]
            }
        }
        return ring
    }

    /// Ligne simplifiée, sans s'écarter de plus de `tolerance` mètres.
    private static func thinned(_ line: [PlanePoint], _ tolerance: Double) -> [PlanePoint] {
        guard line.count > 2, let a = line.first, let b = line.last else { return line }
        let far = line.indices.dropFirst().dropLast().map { ($0, Outline.distance(line[$0], [a, b])) }.max { $0.1 < $1.1 }
        guard let far, far.1 > tolerance else { return [a, b] }
        return thinned(Array(line[...far.0]), tolerance).dropLast() + thinned(Array(line[far.0...]), tolerance)
    }

    // MARK: Arbres

    /// Arbres des bois, et quelques-uns au bord des champs. Inventés, mais toujours les mêmes à un endroit donné.
    static func plants(woods: [[[PlanePoint]]], fields: [[PlanePoint]], roads: [Gardens.Road], buildings: [CityBuilding], water: [[PlanePoint]],
                       around place: PlanePoint, radius: Double = 420, most: Int = 260) -> [Gardens.Plant] {
        var busy = cells(along: roads, margin: 5, around: place, radius: radius + 300)
        for one in buildings where (one.center - place).length < radius + 200 {
            let box = Outline.Box(around: one.pieces.flatMap(\.outline)).widened(by: 6), a = Cell(box.low, 5), b = Cell(box.high, 5)
            for x in a.x...b.x { for y in a.y...b.y { busy.insert(Cell(x: x, y: y)) } }
        }
        func isFree(_ p: PlanePoint) -> Bool {
            (p - place).length < radius && !busy.contains(Cell(p, 5)) && !water.contains { Outline.contains(p, $0) }
        }
        func plant(_ p: PlanePoint, _ h: Int, pines: Int) -> Gardens.Plant {
            Gardens.Plant(model: h % 10 < pines ? "tree-pine" : h % 10 == 9 ? "tree-poplar" : "tree-leafy", point: p,
                          bearing: Double(h / 10 % 360), size: 0.95 + Double(h / 3600 % 50) / 100)
        }
        var found: [Gardens.Plant] = [], taken: Set<Cell> = []
        let forests = woods.filter { !$0.isEmpty }.map { (rings: $0, box: Outline.Box(around: $0[0])) }
        let size = 15.0, middle = Cell(place, size), reach = Int(radius / size)
        for x in middle.x - reach...middle.x + reach {
            for y in middle.y - reach...middle.y + reach {
                let h = draw(x, y)
                // Une clairière ici et là.
                guard h / 7 % 100 < 72 else { continue }
                let p = PlanePoint(x: (Double(x) + 0.1 + Double(h / 700 % 80) / 100) * size, y: (Double(y) + 0.1 + Double(h / 56_000 % 80) / 100) * size)
                guard isFree(p), forests.contains(where: { $0.box.contains(p) && Outline.contains(p, $0.rings[0]) && !$0.rings.dropFirst().contains { Outline.contains(p, $0) } }) else { continue }
                found.append(plant(p, h / 13, pines: 4))
            }
        }
        for field in fields {
            for (a, b) in zip(field, field.dropFirst() + field.prefix(1)) {
                let length = (b - a).length
                // Les coupes de la carte entre deux carrés sont parfaitement droites : ce ne sont pas des haies.
                guard length > 1, abs(b.x - a.x) > 0.05, abs(b.y - a.y) > 0.05 else { continue }
                for d in stride(from: 6, to: length, by: 13) {
                    let p = a + (b - a) * (d / length), c = Cell(p, 13), h = draw(c.x, c.y)
                    guard h / 7 % 100 < 30, isFree(p), taken.insert(c).inserted else { continue }
                    found.append(plant(p, h / 13, pines: 0))
                }
            }
        }
        // Les plus proches d'abord : chaque arbre coûte un peu à dessiner.
        return Array(found.sorted { ($0.point - place).length < ($1.point - place).length }.prefix(most))
    }

    /// Côté des cases qui suivent les routes, en mètres.
    private static let fine = 5.0

    /// Cases prises par les routes, élargies de `margin`.
    static func cells(along roads: [Gardens.Road], margin: Double, around place: PlanePoint, radius: Double) -> Set<Cell> {
        var cells: Set<Cell> = []
        for road in roads {
            let reach = Int(((road.half + margin) / fine).rounded(.up))
            for (a, b) in zip(road.points, road.points.dropFirst()) where (a - place).length < radius {
                let count = max(Int((b - a).length / 4), 1)
                for i in 0...count {
                    let c = Cell(a + (b - a) * (Double(i) / Double(count)), fine)
                    for x in -reach...reach { for y in -reach...reach { cells.insert(Cell(x: c.x + x, y: c.y + y)) } }
                }
            }
        }
        return cells
    }

    /// La chaussée, au mètre près. Les rues sont rangées par cases pour ne mesurer que les plus proches.
    struct Asphalt {
        private static let size = 20.0
        private var nearby: [Cell: [(a: PlanePoint, b: PlanePoint, half: Double)]] = [:]

        init(_ roads: [Gardens.Road], around place: PlanePoint, radius: Double) {
            for road in roads {
                for (a, b) in zip(road.points, road.points.dropFirst()) where Outline.distance(place, [a, b]) < radius {
                    let count = max(Int((b - a).length / 10), 1)
                    var cells: Set<Cell> = []
                    for i in 0...count {
                        let c = Cell(a + (b - a) * (Double(i) / Double(count)), Self.size)
                        for x in -1...1 { for y in -1...1 { cells.insert(Cell(x: c.x + x, y: c.y + y)) } }
                    }
                    for cell in cells { nearby[cell, default: []].append((a, b, road.half)) }
                }
            }
        }

        func contains(_ p: PlanePoint, margin: Double) -> Bool {
            nearby[Cell(p, Self.size)]?.contains { Outline.distance(p, [$0.a, $0.b]) < $0.half + margin } ?? false
        }
    }

    /// Morceaux de la ligne qui restent hors de la chaussée, à `margin` mètres près.
    static func split(_ line: [PlanePoint], outside asphalt: Asphalt, margin: Double) -> [[PlanePoint]] {
        var parts: [[PlanePoint]] = [], part: [PlanePoint] = []
        func end() { if part.count > 1 { parts.append(part) }; part = [] }
        for (a, b) in zip(line, line.dropFirst()) {
            let count = max(Int(((b - a).length / 2).rounded(.up)), 1)
            for i in 0...count {
                let p = a + (b - a) * (Double(i) / Double(count))
                if asphalt.contains(p, margin: margin) { end() } else if part.last != p { part.append(p) }
            }
        }
        end()
        return parts
    }

    /// Découpe une ligne selon le sol qu'elle traverse. Un point au sol inconnu prend celui du point connu le plus proche, à `reach` mètres au plus.
    static func runs(along line: [PlanePoint], reach: Double, otherwise: String?, ground: (PlanePoint) -> String?) -> [(String, [PlanePoint])] {
        let known = line.map(ground)
        let all = line.indices.map { i in
            known[i] ?? line.indices.filter { known[$0] != nil && (line[$0] - line[i]).length <= reach }
                .min { (line[$0] - line[i]).length < (line[$1] - line[i]).length }.flatMap { known[$0] } ?? otherwise
        }
        var runs: [(String, [PlanePoint])] = []
        for i in line.indices.dropFirst() {
            guard let kind = all[i - 1] else { continue }
            if let last = runs.last, last.0 == kind, last.1.last == line[i - 1] { runs[runs.count - 1].1.append(line[i]) } else { runs.append((kind, [line[i - 1], line[i]])) }
        }
        return runs
    }

    static func draw(_ x: Int, _ y: Int) -> Int {
        var h = UInt64(bitPattern: Int64(x) &* 73_856_093 ^ Int64(y) &* 19_349_663) &* 0x9E37_79B9_7F4A_7C15
        h ^= h >> 31
        h = h &* 0xBF58_476D_1CE4_E5B9
        return Int((h ^ (h >> 29)) >> 8)
    }
}
