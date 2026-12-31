import CoreGraphics
import CoreLocation
import Foundation

/// Hauteurs mesurées par la Région de Bruxelles-Capitale (UrbIS - Constructions 3D, licence CC0).
///
/// La carte donne une seule hauteur par bâtiment, souvent fausse à Bruxelles. Ce fichier donne chaque niveau de toit :
/// son contour et sa vraie hauteur. Il est rangé par cases, lues seulement quand on s'en approche.
final class MeasuredLevels: @unchecked Sendable {
    struct Level { var height: Double, rise: Double; var rings: [[CLLocationCoordinate2D]] }

    struct Placed { var height: Double; var rings: [[PlanePoint]]; var box: Outline.Box }

    private struct Cell: Hashable { var x: Int, y: Int }

    static let shared = MeasuredLevels(Bundle.main.url(forResource: "bruxelles", withExtension: "niveaux"))

    private let data: Data
    private var places: [Cell: (start: Int, size: Int)] = [:]

    init(_ url: URL?) {
        data = url.flatMap { try? Data(contentsOf: $0, options: .mappedIfSafe) } ?? Data()
        guard data.count > 4 else { return }
        func number(_ i: Int) -> Int32 { data.withUnsafeBytes { Int32(littleEndian: $0.loadUnaligned(fromByteOffset: i, as: Int32.self)) } }
        let count = Int(number(0)), first = 4 + count * 20
        for i in 0..<count {
            let at = 4 + i * 20
            places[Cell(x: Int(number(at)), y: Int(number(at + 4)))] = (first + Int(number(at + 8)), Int(number(at + 12)))
        }
    }

    /// Niveaux d'une case, sans ceux des autres villes : hors de Bruxelles, rien n'est lu.
    private func levels(_ cell: Cell) -> [Level] {
        guard let place = places[cell],
              let bytes = try? (data.subdata(in: place.start..<place.start + place.size) as NSData).decompressed(using: .lzma) as Data else { return [] }
        return bytes.withUnsafeBytes { raw in
            var i = 0
            func unsigned() -> Int {
                var value = 0, shift = 0
                while true {
                    let byte = Int(raw[i]); i += 1
                    value |= (byte & 127) << shift
                    if byte < 128 { return value }
                    shift += 7
                }
            }
            func signed() -> Int { let n = unsigned(); return n & 1 == 0 ? n >> 1 : -((n + 1) >> 1) }
            var x = cell.x * 8000, y = cell.y * 5000
            return (0..<signed()).map { _ in
                let height = Double(signed()) / 2, rise = Double(signed()) / 2
                let rings = (0..<signed()).map { _ in
                    (0..<signed()).map { _ -> CLLocationCoordinate2D in
                        x += signed(); y += signed()
                        return .init(latitude: Double(y) / 1e6, longitude: Double(x) / 1e6)
                    }
                }
                return Level(height: height, rise: rise, rings: rings)
            }
        }
    }

    // MARK: Mesure

    /// Niveaux d'une case, rangés par petits carrés de 40 m.
    private struct Block {
        var levels: [Placed]
        var near: [Cell: [Int]] = [:]

        static func spot(_ p: PlanePoint) -> Cell { Cell(x: Int((p.x / 40).rounded(.down)), y: Int((p.y / 40).rounded(.down))) }

        init(_ levels: [Placed]) {
            self.levels = levels
            for (i, level) in levels.enumerated() {
                let a = Self.spot(level.box.low), b = Self.spot(level.box.high)
                for x in a.x...b.x { for y in a.y...b.y { near[Cell(x: x, y: y), default: []].append(i) } }
            }
        }

        func touching(_ box: Outline.Box) -> [Placed] {
            let a = Self.spot(box.low), b = Self.spot(box.high)
            var found: Set<Int> = []
            for x in a.x...b.x { for y in a.y...b.y { found.formUnion(near[Cell(x: x, y: y)] ?? []) } }
            return found.sorted().map { levels[$0] }.filter { $0.box.touches(box) }
        }
    }

    /// Donne leur vraie hauteur aux bâtiments pas encore mesurés, et prépare leurs niveaux.
    func measured(_ buildings: [Double: CityBuilding], plane: LocalPlane) -> [Double: CityBuilding] {
        let fresh = buildings.values.filter { !$0.isMeasured }
        guard !fresh.isEmpty else { return buildings }
        func index(_ degrees: Double, _ size: Double) -> Int { Int((degrees * 1e6 / size).rounded(.down)) }
        let sites = fresh.map { building -> (building: CityBuilding, box: Outline.Box, cells: [Cell]) in
            let box = Outline.Box(around: building.pieces.flatMap(\.outline)), a = plane.coordinate(box.low), b = plane.coordinate(box.high)
            let cells = (index(a.longitude, 8000)...index(b.longitude, 8000)).flatMap { x in
                (index(a.latitude, 5000)...index(b.latitude, 5000)).map { Cell(x: x, y: $0) }
            }
            return (building, box, cells.filter { places[$0] != nil })
        }
        // Chaque case n'est lue qu'une fois, et le calcul se partage entre les cœurs.
        let cells = Array(Set(sites.flatMap(\.cells)))
        let blocks = Dictionary(uniqueKeysWithValues: zip(cells, Self.shared(cells) { cell in
            Block(self.levels(cell).map { level in
                let rings = level.rings.map { $0.map(plane.point) }
                return Placed(height: level.height, rings: rings, box: .init(around: rings.flatMap { $0 }))
            })
        }))
        let done = Self.shared(sites) { site in
            var near: [Placed] = []
            for cell in site.cells {
                // Au bord de deux cases, le même niveau est rangé dans les deux.
                near += (blocks[cell]?.touching(site.box) ?? []).filter { new in !near.contains { $0.height == new.height && $0.box == new.box } }
            }
            return site.building.measured(with: near, box: site.box)
        }
        return done.reduce(into: buildings) { $0[$1.id] = $1 }
    }

    /// Même calcul pour chaque élément, sur quatre cœurs au plus : la carte garde les autres.
    private static func shared<Item, Result>(_ items: [Item], _ work: (Item) -> Result) -> [Result] {
        let groups = min(4, items.count), lock = NSLock()
        var results: [[Result]] = Array(repeating: [], count: groups)
        DispatchQueue.concurrentPerform(iterations: groups) { group in
            let mine = stride(from: group, to: items.count, by: groups).map { work(items[$0]) }
            lock.withLock { results[group] = mine }
        }
        return items.indices.map { results[$0 % groups][$0 / groups] }
    }
}

extension CityBuilding {
    struct Part { var height: Double; var shape: [[[PlanePoint]]] }

    /// Différence de hauteur à partir de laquelle un niveau se voit.
    private static let step = 2.0

    func measured(with near: [MeasuredLevels.Placed], box: Outline.Box) -> CityBuilding {
        var result = self
        result.isMeasured = true
        result.mapHeight = height
        // Des points répartis sur le bâtiment disent quels niveaux le couvrent.
        guard !near.isEmpty else { return result }
        let count = area > 400 ? 20 : 12
        var total = 0, hits: [Int: Int] = [:]
        for i in 0..<count { for j in 0..<count {
            let p = PlanePoint(x: box.low.x + (box.high.x - box.low.x) * (Double(i) + 0.5) / Double(count),
                               y: box.low.y + (box.high.y - box.low.y) * (Double(j) + 0.5) / Double(count))
            guard shape.contains(where: { rings in rings.reduce(false) { $0 != Outline.contains(p, $1) } }) else { continue }
            total += 1
            let over = near.indices.filter { n in near[n].box.contains(p) && near[n].rings.reduce(false) { $0 != Outline.contains(p, $1) } }
            if let top = over.max(by: { near[$0].height < near[$1].height }) { hits[top, default: 0] += 1 }
        } }
        // Absent du relevé, ou trop différent : on garde ce que dit la carte.
        guard total > 0, hits.values.reduce(0, +) * 2 >= total else { return result }
        var groups: [(height: Double, weight: Int, members: [Int])] = []
        for (i, weight) in hits.sorted(by: { near[$0.key].height < near[$1.key].height }) {
            if let last = groups.last, near[i].height - last.height < Self.step {
                let sum = last.weight + weight
                groups[groups.count - 1] = ((last.height * Double(last.weight) + near[i].height * Double(weight)) / Double(sum), sum, last.members + [i])
            } else { groups.append((near[i].height, weight, [i])) }
        }
        let share = area / Double(total), seen = groups.reduce(0) { $0 + $1.weight }
        let kept = groups.filter { Double($0.weight) * share > 14 && $0.weight * 100 >= seen * 7 }
        guard let largest = (kept.isEmpty ? groups : kept).max(by: { $0.weight < $1.weight }) else { return result }
        result.height = max(largest.height, 2.4)
        guard kept.count > 1 else { return result }

        // Du plus haut au plus bas, chaque niveau prend sa place ; le plus bas reçoit le reste.
        var rest = Outline.path(shape), parts: [Part] = []
        for group in kept.dropFirst().reversed() {
            var level = Outline.path([])
            // Un peu élargi : relevé et carte ne tombent pas au centimètre près, il resterait un liseré plus bas.
            for i in group.members { level = level.union(Outline.path([near[i].rings]).union(Outline.path([near[i].rings]).copy(strokingWithWidth: 1.4, lineCap: .butt, lineJoin: .miter, miterLimit: 3))) }
            let taken = Outline.shapes(rest.intersection(level), smallest: 10)
            guard !taken.isEmpty else { continue }
            rest = rest.subtracting(level)
            parts.append(Part(height: max(group.height, 2.4), shape: taken))
        }
        let left = Outline.shapes(rest, smallest: 6)
        if !left.isEmpty { parts.append(Part(height: max(kept[0].height, 2.4), shape: left)) }
        guard parts.count > 1 else { return result }
        result.parts = parts
        // L'allure se choisit sur le corps principal, pas sur une petite avancée.
        result.height = parts.filter { part in part.shape.reduce(0) { $0 + Outline.area($1[0]) } > area * 0.15 }.map(\.height).max() ?? result.height
        return result
    }

    private static let partStep = 4_398_046_511_104.0
    /// Bâtiment auquel appartient un niveau.
    static func owner(_ id: Double) -> Double { id.truncatingRemainder(dividingBy: partStep) }

    /// Un volume par niveau, ou le bâtiment lui-même s'il n'en a qu'un.
    var volumes: [CityBuilding] {
        guard !parts.isEmpty else { return [self] }
        let sized = parts.map { part in (part, part.shape.reduce(0) { $0 + Outline.area($1[0]) }) }.sorted { $0.1 > $1.1 }
        return sized.enumerated().compactMap { i, item in
            guard var one = CityBuilding(id: id + Double(i) * Self.partStep, height: item.0.height, base: 0, type: type, polygons: item.0.shape) else { return nil }
            one.isMeasured = true
            one.whole = area
            one.style = style
            // Le corps principal garde le toit de sa rangée ; les autres niveaux sont plats.
            if i > 0 {
                one.isSide = true
                one.style?.party = nil
                one.style?.row = one.id
                if item.0.height < 6 { one.style?.hasShop = false }
            }
            return one
        }
    }

    /// Bâtiments à dessiner. Seuls ceux de `fresh` sont découpés, les autres le sont déjà dans `drawn`.
    /// Les morceaux donnés par la carte disparaissent là où un relevé plus précis existe.
    static func drawn(_ buildings: [Double: CityBuilding], fresh: Set<Double>, after drawn: [Double: CityBuilding]) -> [Double: CityBuilding] {
        guard !fresh.isEmpty else { return drawn }
        var all = drawn.filter { id, _ in let owner = owner(id); return buildings[owner] != nil && !fresh.contains(owner) }
        for id in fresh { for volume in buildings[id]?.volumes ?? [] { all[volume.id] = volume } }
        let pieces = buildings.values.filter { $0.type == "building:part" }
        guard !pieces.isEmpty else { return all }
        let wholes = buildings.values.filter { !$0.parts.isEmpty && $0.type != "building:part" }.map { ($0, Outline.Box(around: $0.pieces.flatMap(\.outline))) }
        for piece in pieces {
            let center = piece.center
            if wholes.contains(where: { $0.1.contains(center) && $0.0.pieces.contains { Outline.contains(center, $0.outline) } }) {
                for volume in piece.volumes { all[volume.id] = nil }
            }
        }
        return all
    }

    /// Hauteurs à donner aux volumes simples de la carte, qui ne connaissent que la sienne : celle du corps principal,
    /// et celle du niveau le plus bas, qu'ils ne doivent pas dépasser derrière les façades.
    static func simpleHeights(_ buildings: [Double: CityBuilding], drawn: [Double: CityBuilding]) -> [Double: SimpleHeight] {
        var lowest: [Double: Double] = [:]
        for volume in drawn.values { let id = owner(volume.id); lowest[id] = min(lowest[id] ?? .infinity, volume.height) }
        return buildings.values.reduce(into: [:]) { all, building in
            guard let known = building.mapHeight else { return }
            let low = lowest[building.id] ?? 0
            if low != known || building.height != known { all[building.id] = SimpleHeight(main: lowest[building.id] == nil ? 0 : building.height, low: low) }
        }
    }

    struct SimpleHeight: Equatable { var main: Double, low: Double }
}

extension Outline {
    static func path(_ polygons: [[[PlanePoint]]]) -> CGPath {
        polygons.map { rings -> CGPath in
            let path = CGMutablePath()
            for ring in rings {
                path.addLines(between: ring.map { CGPoint(x: $0.x, y: $0.y) })
                path.closeSubpath()
            }
            return path.normalized(using: .evenOdd)
        }.reduce(CGMutablePath() as CGPath) { $0.isEmpty ? $1 : $0.union($1) }
    }

    /// Formes d'un tracé, cours comprises, sans les éclats.
    static func shapes(_ path: CGPath, smallest: Double) -> [[[PlanePoint]]] {
        var rings: [[PlanePoint]] = []
        path.applyWithBlock { element in
            let p = element.pointee.points
            switch element.pointee.type {
            case .moveToPoint: rings.append([PlanePoint(x: p[0].x, y: p[0].y)])
            case .addLineToPoint: rings[rings.count - 1].append(PlanePoint(x: p[0].x, y: p[0].y))
            default: break
            }
        }
        // Un éclat est long et fin : on compare sa surface à son tour.
        let kept = rings.map { simplified($0) }.filter { ring in
            let around = ring.indices.reduce(0) { $0 + (ring[($1 + 1) % ring.count] - ring[$1]).length }
            return ring.count > 2 && area(ring) > smallest && area(ring) > around * 0.45
        }.sorted { area($0) > area($1) }
        var result: [[[PlanePoint]]] = []
        for ring in kept {
            let depth = kept.filter { area($0) > area(ring) && contains(ring[0], $0) }.count
            if depth % 2 == 0 { result.append([ring]) } else if let owner = result.lastIndex(where: { contains(ring[0], $0[0]) }) { result[owner].append(ring) }
        }
        return result
    }
}

extension Outline.Box: Equatable {
    static func == (a: Self, b: Self) -> Bool { (a.low - b.low).length < 0.01 && (a.high - b.high).length < 0.01 }

    func touches(_ other: Self) -> Bool { low.x < other.high.x && high.x > other.low.x && low.y < other.high.y && high.y > other.low.y }
}
