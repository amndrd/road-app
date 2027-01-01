import Foundation

/// Jardins des quartiers aérés. La carte ne connaît que les parcs : autour des villas, elle laisse un sol vide.
///
/// Rien n'est relevé sur place : herbe, haies et arbres se déduisent de l'espace entre les maisons.
/// Ils sont inventés, mais toujours les mêmes à un endroit donné.
struct Gardens {
    struct Road { var points: [PlanePoint]; var half: Double; var hasHedge: Bool }

    struct Plant: Equatable { var model: String; var point: PlanePoint; var bearing: Double; var size: Double }

    /// Bâtiments entourés d'herbe plutôt que de pavés.
    var homes: Set<Double> = []
    /// Les autres bâtiments vus, pour revenir aux pavés si un quartier se révèle dense.
    var others: Set<Double> = []
    /// Contours au sol des maisons à jardin, et des bâtiments pavés qui les touchent.
    var lawns: [Double: [PlanePoint]] = [:]
    var edges: [Double: [PlanePoint]] = [:]
    var plants: [Plant] = []
    var hedges: [[PlanePoint]] = []
    /// Haies fines entre deux jardins mitoyens (voir `Courtyards`).
    var fences: [[PlanePoint]] = []
    var pools: [[PlanePoint]] = []

    /// Part du sol bâtie au-delà de laquelle un quartier n'est plus fait de villas avec jardin.
    static let densest = 0.24
    /// Des pavillons séparés les uns des autres ont un jardin même quand ils sont plus serrés.
    static let densestDetached = 0.4

    private struct Cell: Hashable {
        var x: Int, y: Int
        init(x: Int, y: Int) { (self.x, self.y) = (x, y) }
        init(_ p: PlanePoint, _ size: Double) { (x, y) = (Int((p.x / size).rounded(.down)), Int((p.y / size).rounded(.down))) }
        func around(_ n: Int) -> [Cell] { (-n...n).flatMap { i in (-n...n).map { Cell(x: x + i, y: y + $0) } } }
    }

    /// `closed` : terrains qui ont déjà leur décor ou n'en veulent pas (parcs, eau, terrains de sport, parkings, champs).
    static func grow(buildings: [CityBuilding], roads: [Road], closed: [[PlanePoint]], water: [[PlanePoint]] = [], trees: [PlanePoint],
                     around place: PlanePoint, radius: Double = 420) -> Gardens {
        var gardens = Gardens()
        let block = 45.0
        var built: [Cell: (all: Double, work: Double)] = [:], houses: [Cell: [(outlines: [[PlanePoint]], box: Outline.Box, isHome: Bool)]] = [:]
        let near = buildings.filter { $0.base == 0 && ($0.center - place).length < radius + 400 }
        for one in near {
            built[Cell(one.center, block), default: (0, 0)].all += one.area
            if one.isWork { built[Cell(one.center, block), default: (0, 0)].work += one.area }
        }
        // Maisons d'un seul tenant, sans mur commun avec la voisine.
        let main = near.filter { $0.area > 45 }.map { (one: $0, outline: $0.pieces.first?.outline ?? [], box: Outline.Box(around: $0.pieces.first?.outline ?? [])) }
        var neighbours: [Cell: [Int]] = [:]
        for (i, house) in main.enumerated() { neighbours[Cell(house.one.center, block), default: []].append(i) }
        var detached: [Cell: (yes: Double, all: Double)] = [:]
        for (i, house) in main.enumerated() {
            let cell = Cell(house.one.center, block)
            let touches = house.one.area > 420 || cell.around(1).contains { (neighbours[$0] ?? []).contains { j in
                j != i && main[j].one.id != house.one.id && house.outline.contains { main[j].box.widened(by: 0.8).contains($0) && Outline.distance($0, main[j].outline) < 0.8 }
            } }
            detached[cell, default: (0, 0)].all += 1
            if !touches { detached[cell, default: (0, 0)].yes += 1 }
        }
        let airy = near.map { one -> Bool in
            var all = 0.0, work = 0.0
            for cell in Cell(one.center, block).around(1) { if let b = built[cell] { all += b.all; work += b.work } }
            var alone = 0.0, count = 0.0
            for cell in Cell(one.center, block).around(1) { if let d = detached[cell] { alone += d.yes; count += d.all } }
            let limit = count > 3 && alone > count * 0.7 ? densestDetached : densest
            return !one.isWork && all < limit * 9 * block * block && work < all * 0.5
        }
        var votes: [Cell: (yes: Int, all: Int)] = [:]
        for (one, isAiry) in zip(near, airy) {
            votes[Cell(one.center, block), default: (0, 0)].all += 1
            if isAiry { votes[Cell(one.center, block), default: (0, 0)].yes += 1 }
        }
        for (one, isAiry) in zip(near, airy) {
            // Une maison à jardin seule au milieu d'une rue dense aurait l'air d'une erreur.
            var yes = 0, count = 0
            for cell in Cell(one.center, block).around(2) { if let v = votes[cell] { yes += v.yes; count += v.all } }
            let isHome = isAiry && yes * 10 >= count * 6
            let id = CityBuilding.owner(one.id)
            if isHome { gardens.homes.insert(id) } else { gardens.others.insert(id) }
            let outlines = one.pieces.map(\.outline), box = Outline.Box(around: outlines.flatMap { $0 })
            let a = Cell(box.low, block), b = Cell(box.high, block)
            for x in a.x...b.x { for y in a.y...b.y { houses[Cell(x: x, y: y), default: []].append((outlines, box, isHome)) } }
        }
        gardens.others.subtract(gardens.homes)
        guard !gardens.homes.isEmpty else { return gardens }
        let green = Set(near.filter { gardens.homes.contains(CityBuilding.owner($0.id)) }.map { Cell($0.center, block) })
        for one in near {
            let id = CityBuilding.owner(one.id)
            guard let outline = one.pieces.first?.outline else { continue }
            if gardens.homes.contains(id) {
                gardens.lawns[id] = outline
            } else if Cell(one.center, block).around(3).contains(where: green.contains) {
                gardens.edges[id] = outline
            }
        }

        /// Distance à la maison la plus proche, et si c'est une maison avec jardin.
        func nearestHouse(_ p: PlanePoint) -> (distance: Double, isHome: Bool) {
            var best = (99.0, false)
            for cell in Cell(p, block).around(1) {
                for house in houses[cell] ?? [] where house.box.widened(by: best.0).contains(p) {
                    let distance = house.outlines.reduce(99) { min($0, Outline.distance(p, $1)) }
                    if distance < best.0 { best = (distance, house.isHome) }
                }
            }
            return best
        }

        // Une piscine n'a pas de rives : on la redessine nette, sans le halo de l'eau.
        for ring in water where 8...260 ~= Outline.area(ring) && (Outline.center(ring) - place).length < radius + 200 {
            let house = nearestHouse(Outline.center(ring))
            if house.isHome, house.distance < 60, !gardens.pools.contains(ring) { gardens.pools.append(ring) }
        }

        var streets: [Cell: [(a: PlanePoint, b: PlanePoint, half: Double, road: Int)]] = [:]
        for (i, road) in roads.enumerated() {
            for (a, b) in zip(road.points, road.points.dropFirst()) where (a - place).length < radius + 300 {
                let steps = max(Int((b - a).length / 10), 1)
                for cell in Set((0...steps).map { Cell(a + (b - a) * (Double($0) / Double(steps)), 20) }) { streets[cell, default: []].append((a, b, road.half, i)) }
            }
        }
        /// Espace libre jusqu'au bord de la chaussée la plus proche.
        func roadside(_ p: PlanePoint, except own: Int? = nil) -> Double {
            var best = 99.0
            for cell in Cell(p, 20).around(1) {
                for s in streets[cell] ?? [] where s.road != own { best = min(best, Outline.distance(p, [s.a, s.b]) - s.half) }
            }
            return best
        }
        let grounds = (closed + water).filter { $0.count > 2 }.map { (ring: $0, box: Outline.Box(around: $0)) }
        func isClosed(_ p: PlanePoint, margin: Double) -> Bool {
            grounds.contains { $0.box.widened(by: margin).contains(p) && Outline.distance(p, $0.ring) < margin }
        }

        // Haies le long des rues, interrompues aux entrées et aux croisements.
        for (i, road) in roads.enumerated() where road.hasHedge {
            for side in [1.0, -1] {
                var line: [PlanePoint] = []
                func end() {
                    if line.count > 2 { gardens.hedges.append(line) }
                    line = []
                }
                for (a, b) in zip(road.points, road.points.dropFirst()) {
                    let length = (b - a).length
                    guard length > 0.5, (a - place).length < radius + 200 else { end(); continue }
                    let along = (b - a) * (1 / length), out = PlanePoint(x: along.y, y: -along.x) * (side * (road.half + 2.6))
                    for d in stride(from: 1.5, to: length, by: 3) {
                        let p = a + along * d + out, house = nearestHouse(p)
                        // Une parcelle sur trois reste ouverte sur la rue.
                        let isOpen = draw(Cell(p, 18), salt: 5) % 3 == 0
                        guard !isOpen, (p - place).length < radius, house.isHome, 2.2...28 ~= house.distance,
                              roadside(p, except: i) > 2, roadside(p) > 1.2, !isClosed(p, margin: 1.5) else { end(); continue }
                        line.append(p)
                    }
                }
                end()
            }
        }

        // Arbres et buissons, posés sur une grille irrégulière.
        let step = 8.0, known = Set(trees.map { Cell($0, step) }), middle = Cell(place, step), reach = Int(radius / step)
        for x in middle.x - reach...middle.x + reach {
            for y in middle.y - reach...middle.y + reach {
                let cell = Cell(x: x, y: y), h = draw(cell, salt: 1)
                let p = PlanePoint(x: (Double(x) + 0.15 + Double(h % 70) / 100) * step, y: (Double(y) + 0.15 + Double(h / 70 % 70) / 100) * step)
                let chance = h / 4900 % 100, distance = (p - place).length
                guard distance < radius, chance < 52 else { continue }
                let isTree = chance < 34
                // Au loin, un arbre sur deux suffit à l'œil.
                if distance > radius * 0.6, h / 490_000 % 2 == 0 { continue }
                let house = nearestHouse(p)
                guard house.isHome, (isTree ? 4.2 : 2.4)...42 ~= house.distance, roadside(p) > (isTree ? 4 : 2.8), !isClosed(p, margin: isTree ? 3 : 1.5),
                      !cell.around(1).contains(where: known.contains) else { continue }
                let model = switch chance {
                case 0..<22: "tree-leafy"
                case 22..<29: "tree-pine"
                case 29..<32: "tree-poplar"
                case 32..<34: "tree-blossom"
                default: "park-bush"
                }
                // Les grands arbres poussent loin des murs.
                let size = isTree ? min(0.75 + Double(h / 97 % 60) / 100, 0.6 + house.distance / 14) : 0.8 + Double(h / 97 % 50) / 100
                gardens.plants.append(Plant(model: model, point: p, bearing: Double(h % 360), size: size))
            }
        }
        return gardens
    }

    private static func draw(_ cell: Cell, salt: Int) -> Int {
        var h = UInt64(bitPattern: Int64(cell.x) &* 73_856_093 ^ Int64(cell.y) &* 19_349_663 ^ Int64(salt) &* 83_492_791) &* 0x9E37_79B9_7F4A_7C15
        h ^= h >> 31
        h = h &* 0xBF58_476D_1CE4_E5B9
        return Int((h ^ (h >> 29)) >> 8)
    }
}

private extension CityBuilding {
    /// Commerces, bureaux, usines et édifices publics ont des cours, pas des jardins.
    var isWork: Bool { hasShop || [.hall, .office, .tower, .civic].contains(design) }
}
