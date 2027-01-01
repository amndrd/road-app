import Foundation

/// Jardins au cœur des îlots : le terrain fermé derrière les rangées de maisons. La carte ne les connaît pas.
///
/// Leur place se déduit des bâtiments et des rues, partout dans le monde. Ce qu'on y plante est inventé,
/// mais toujours pareil à un endroit donné.
struct Courtyards {
    typealias Cell = Countryside.Cell

    /// Côté d'une case, en mètres.
    static let step = 3.0
    /// Ce qu'on atteint depuis la chaussée en moins de tant de mètres est un trottoir, un parvis ou une entrée.
    private static let front = 15.0
    /// Plus petit cœur d'îlot en herbe. En dessous, c'est une cour.
    private static let smallest = 260.0

    /// Le jardin lui-même : là où l'on peut planter.
    private(set) var grass: Set<Cell> = []
    /// Ce qu'on peint : le même, prolongé dans les recoins et jusque sous les murs. Vu d'en haut, l'herbe s'arrête net aux façades.
    private(set) var lawn: Set<Cell> = []

    struct Decor { var plants: [Gardens.Plant] = []; var hedges: [[PlanePoint]] = [] }

    /// `closed` : sols qui ont déjà leur décor ou qui n'en veulent pas.
    mutating func update(buildings: [CityBuilding], roads: [Gardens.Road], closed: [[PlanePoint]], around place: PlanePoint, radius: Double = 700) {
        let size = Self.step, middle = Cell(place, size), reach = Int(radius / size), side = 2 * reach + 1
        let low = Cell(x: middle.x - reach, y: middle.y - reach)
        func index(_ c: Cell) -> Int? {
            let x = c.x - low.x, y = c.y - low.y
            return x >= 0 && y >= 0 && x < side && y < side ? y * side + x : nil
        }
        /// Cases dont le centre est dans le contour.
        func fill(_ ring: [PlanePoint], _ body: (Int) -> Void) {
            guard ring.count > 2 else { return }
            let box = Outline.Box(around: ring), from = max(Cell(box.low, size).y, low.y), to = min(Cell(box.high, size).y, low.y + side - 1)
            guard from <= to else { return }
            for y in from...to {
                let level = (Double(y) + 0.5) * size
                var cuts: [Double] = []
                for i in ring.indices {
                    let a = ring[i], b = ring[(i + 1) % ring.count]
                    if (a.y > level) != (b.y > level) { cuts.append(a.x + (level - a.y) / (b.y - a.y) * (b.x - a.x)) }
                }
                cuts.sort()
                for i in stride(from: 0, to: cuts.count - 1, by: 2) {
                    let a = max(Int((cuts[i] / size - 0.5).rounded(.up)), low.x), b = min(Int((cuts[i + 1] / size - 0.5).rounded(.down)), low.x + side - 1)
                    if a <= b { for x in a...b { body((y - low.y) * side + x - low.x) } }
                }
            }
        }

        let near = buildings.filter { ($0.center - place).length < radius * 1.5 + 60 }
        var owner = [Int32](repeating: -1, count: side * side), isPaved = [Bool](repeating: false, count: side * side)
        for (i, one) in near.enumerated() { for piece in one.pieces { fill(piece.outline) { owner[$0] = Int32(i) } } }
        for ring in closed { fill(ring) { isPaved[$0] = true } }

        // De la rue vers l'intérieur, sans traverser les murs.
        var walk = [UInt8](repeating: .max, count: side * side), queue: [Int] = []
        for road in roads {
            for (a, b) in zip(road.points, road.points.dropFirst()) where (a - place).length < radius * 1.5 + 200 {
                let count = max(Int((b - a).length / size), 1), wide = Int((road.half / size).rounded(.up))
                for i in 0...count {
                    let c = Cell(a + (b - a) * (Double(i) / Double(count)), size)
                    for x in -wide...wide { for y in -wide...wide {
                        guard let k = index(Cell(x: c.x + x, y: c.y + y)) else { continue }
                        isPaved[k] = true
                        // Une allée de service ne fait pas de la cour une rue.
                        if road.half > 3, owner[k] < 0, walk[k] != 0 { walk[k] = 0; queue.append(k) }
                    } }
                }
            }
        }
        func sides(_ k: Int) -> [Int] {
            let x = k % side
            return [x > 0 ? k - 1 : -1, x < side - 1 ? k + 1 : -1, k - side, k + side].filter { $0 >= 0 && $0 < side * side }
        }
        var next = 0
        while next < queue.count {
            let k = queue[next]; next += 1
            guard Double(walk[k] + 1) * size <= Self.front else { continue }
            for n in sides(k) where owner[n] < 0 && walk[n] == .max { walk[n] = walk[k] + 1; queue.append(n) }
        }

        // Le bâtiment le plus proche de chaque case dit à qui est le terrain.
        let kinds = near.map { one -> UInt8 in one.isAnnex ? 0 : Self.isHome(one) ? 1 : 2 }
        var nearest = [UInt8](repeating: 0, count: side * side), far = [UInt8](repeating: .max, count: side * side)
        queue = []; next = 0
        for k in owner.indices where owner[k] >= 0 && kinds[Int(owner[k])] > 0 { nearest[k] = kinds[Int(owner[k])]; far[k] = 0; queue.append(k) }
        while next < queue.count {
            let k = queue[next]; next += 1
            guard far[k] < 22 else { continue }
            for n in sides(k) where owner[n] < 0 && far[n] == .max { far[n] = far[k] + 1; nearest[n] = nearest[k]; queue.append(n) }
        }
        let isFree = owner.indices.map { owner[$0] < 0 && !isPaved[$0] && walk[$0] == .max && nearest[$0] != 2 }

        // On retire ce qui est plus étroit que trois cases : passages et courettes.
        var isWide = [Bool](repeating: false, count: side * side)
        for y in 1..<side - 1 { for x in 1..<side - 1 {
            let k = y * side + x
            guard [k - side - 1, k - side, k - side + 1, k - 1, k, k + 1, k + side - 1, k + side, k + side + 1].allSatisfy({ isFree[$0] }) else { continue }
            for dy in -1...1 { for dx in -1...1 { isWide[k + dy * side + dx] = true } }
        } }

        var seen = [Bool](repeating: false, count: side * side), yards: [[Int]] = [], unsure: Set<Cell> = []
        func cell(_ k: Int) -> Cell { Cell(x: low.x + k % side, y: low.y + k / side) }
        for start in isWide.indices where isWide[start] && !seen[start] {
            var yard = [start], i = 0, homes = 0, works = 0, open = 0, isCut = false
            seen[start] = true
            while i < yard.count {
                let k = yard[i]; i += 1
                let x = k % side, y = k / side
                if x < 2 || y < 2 || x > side - 3 || y > side - 3 { isCut = true }
                for n in sides(k) {
                    if isWide[n] { if !seen[n] { seen[n] = true; yard.append(n) } } else if owner[n] >= 0 {
                        switch kinds[Int(owner[n])] { case 1: homes += 1; case 2: works += 1; default: break }
                    } else if walk[n] != .max { open += 1 }
                }
            }
            // À cheval sur le bord de la zone lue : on garde ce qu'on en savait.
            if isCut { unsure.formUnion(yard.map(cell)); continue }
            let isYard = Double(yard.count) * size * size > Self.smallest && homes > works * 2 && homes > open
            if isYard { yards.append(yard) }
        }
        let border = 2
        func outdated(_ c: Cell) -> Bool {
            guard let k = index(c) else { return (PlanePoint(x: Double(c.x) * size, y: Double(c.y) * size) - place).length > 1300 }
            let x = k % side, y = k / side
            return !(unsure.contains(c) || x < border || y < border || x >= side - border || y >= side - border)
        }
        // Un carré à cheval sur le bord garde aussi ses recoins.
        for c in unsure where lawn.contains(c) { for x in -5...5 { for y in -5...5 { let n = Cell(x: c.x + x, y: c.y + y); if lawn.contains(n) { unsure.insert(n) } } } }
        grass = grass.filter { !outdated($0) }
        lawn = lawn.filter { !outdated($0) }
        for yard in yards {
            grass.formUnion(yard.map(cell))
            var all = Set(yard), rim = yard
            for pass in 0..<5 {
                // D'abord les recoins trop étroits pour compter, puis deux cases sous les murs.
                rim = rim.flatMap(sides).filter { (pass < 3 ? isFree[$0] : owner[$0] >= 0) && all.insert($0).inserted }
                if pass == 2 { rim = Array(all) }
            }
            lawn.formUnion(all.map(cell))
        }
    }

    /// Un immeuble haut ou large donne sur une cour ; une maison, même avec une boutique en bas, sur un jardin.
    private static func isHome(_ one: CityBuilding) -> Bool {
        guard one.height < 20 else { return false }
        if one.area < 420 { return ![.hall, .office, .tower, .civic].contains(one.design) }
        // À Londres, toute une rangée de maisons ne fait souvent qu'un bâtiment : long, bas et peu profond.
        let half = one.pieces.flatMap(\.walls).reduce(0) { $0 + ($1.1 - $1.0).length } / 2
        return one.height < 15 && one.area < half * 13 && ["building", "building:part", "house", "terrace", "residential", "apartments"].contains(one.type)
    }

    func contains(_ p: PlanePoint) -> Bool { grass.contains(Cell(p, Self.step)) }

    func outlines() -> [[[PlanePoint]]] { Countryside.contours(of: lawn, step: Self.step, smallest: Self.smallest * 0.8, hole: 150, tolerance: 1.6) }

    /// Arbres, buissons, et quelques haies entre voisins. `taken` : arbres déjà là ; `villas` : maisons dont `Gardens` s'occupe déjà.
    func decor(buildings: [CityBuilding], villas: Set<Double>, taken: [PlanePoint], around place: PlanePoint, radius: Double = 380) -> Decor {
        var decor = Decor()
        let size = 9.0, known = Set(taken.map { Cell($0, size) }), middle = Cell(place, size), reach = Int(radius / size)
        func isInside(_ p: PlanePoint, _ room: Double) -> Bool {
            [(0, 0), (room, 0), (-room, 0), (0, room), (0, -room)].allSatisfy { contains(p + PlanePoint(x: $0.0, y: $0.1)) }
        }
        var busy: Set<Cell> = []
        for one in buildings where villas.contains(CityBuilding.owner(one.id)) {
            let c = Cell(one.center, 30)
            for x in -1...1 { for y in -1...1 { busy.insert(Cell(x: c.x + x, y: c.y + y)) } }
        }
        for x in middle.x - reach...middle.x + reach {
            for y in middle.y - reach...middle.y + reach {
                let c = Cell(x: x, y: y), h = Countryside.draw(x, y), chance = h / 4900 % 100
                let p = PlanePoint(x: (Double(x) + 0.15 + Double(h % 70) / 100) * size, y: (Double(y) + 0.15 + Double(h / 70 % 70) / 100) * size)
                guard chance < 58, (p - place).length < radius, !known.contains(c), !busy.contains(Cell(p, 30)), isInside(p, chance < 36 ? 4 : 2) else { continue }
                let model = switch chance {
                case 0..<26: "tree-leafy"
                case 26..<29: "tree-pine"
                case 29..<32: "tree-poplar"
                case 32..<36: "tree-blossom"
                default: "park-bush"
                }
                decor.plants.append(.init(model: model, point: p, bearing: Double(h % 360), size: (chance < 36 ? 0.62 : 0.8) + Double(h / 97 % 40) / 100))
            }
        }
        for one in buildings where (one.center - place).length < radius && Self.isHome(one) && !one.isAnnex && !busy.contains(Cell(one.center, 30)) {
            guard Countryside.draw(Int(one.center.x), Int(one.center.y)) % 3 == 0 else { continue }
            // Le mur du fond : le plus long de ceux qui donnent sur le jardin.
            let back = one.pieces.flatMap(\.walls).compactMap { a, b -> (PlanePoint, PlanePoint, Double)? in
                let length = (b - a).length
                guard 4...14 ~= length else { return nil }
                let out = PlanePoint(x: b.y - a.y, y: a.x - b.x) * (1 / length), half = a + (b - a) * 0.5
                return [out, out * -1].first { contains(half + $0 * 5) && !Outline.contains(half + $0, one.pieces[0].outline) }.map { (a, $0, length) }
            }.max { $0.2 < $1.2 }
            guard let (corner, out, _) = back else { continue }
            // Du mur jusqu'au milieu du cœur d'îlot, là où commence le jardin d'en face.
            guard let start = stride(from: 1.0, through: 6, by: 1).first(where: { contains(corner + out * $0) }) else { continue }
            let depth = Double(stride(from: start, through: 60, by: 1.5).prefix { contains(corner + out * $0) }.count) * 1.5
            if depth > 8 { decor.hedges.append([corner + out * start, corner + out * (start + min(depth * 0.46, 22))]) }
        }
        return decor
    }
}
