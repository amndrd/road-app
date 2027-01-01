import CoreGraphics
import Foundation

/// Bâtiment tel que la carte le donne, en mètres.
struct CityBuilding {
    var id: Double
    var height: Double
    var base: Double
    var type: String
    /// Forme complète, cours comprises.
    var shape: [[[PlanePoint]]]
    /// La même, en contours simples : une forme par morceau, sans cour intérieure.
    var pieces: [Piece]
    /// Donnée par `Neighbourhood`, une fois les voisins connus.
    var style: BuildingStyle?
    /// Comparé aux hauteurs relevées sur place (voir `MeasuredLevels`), avec ses niveaux s'il en a plusieurs.
    var isMeasured = false
    var parts: [Part] = []
    /// Hauteur que donnait la carte.
    var mapHeight: Double?
    /// Pour un niveau : surface du bâtiment entier, et si c'est une partie secondaire.
    var whole: Double?
    var isSide = false

    struct Piece {
        var outline: [PlanePoint]
        /// Murs visibles, sans les coupes intérieures.
        var walls: [(PlanePoint, PlanePoint)]
    }

    init?(id: Double, height: Double, base: Double, type: String, polygons: [[[PlanePoint]]]) {
        // La même forme revient souvent plusieurs fois, lue dans des carrés voisins.
        var parts: [[[PlanePoint]]] = []
        for rings in polygons where Outline.area(rings.first ?? []) > 4 {
            let (area, center) = (Outline.area(rings[0]), Outline.center(rings[0]))
            if !parts.contains(where: { abs(Outline.area($0[0]) - area) < area * 0.02 && (Outline.center($0[0]) - center).length < 0.5 }) {
                parts.append(rings)
            }
        }
        shape = Outline.union(parts)
        pieces = shape.flatMap { Outline.withoutHoles($0) } // Toutes les formes tournent dans le même sens.
        guard !pieces.isEmpty, height > base else { return nil }
        (self.id, self.height, self.base, self.type) = (id, height, base, type)
    }

    /// La carte coupe les immeubles au bord de ses carrés : on réunit ce qu'elle donne au fil des lectures.
    func merging(_ other: CityBuilding) -> CityBuilding {
        if abs(other.area - area) < area * 0.02, (other.center - center).length < 0.5 {
            // De loin, la carte simplifie les contours : on garde le plus précis.
            guard other.corners > corners else { return self }
            var precise = other
            precise.style = style
            // Même bâtiment, même hauteur : seuls ses niveaux sont à redécouper, s'il en a.
            if isMeasured, parts.isEmpty { (precise.isMeasured, precise.mapHeight, precise.height) = (true, mapHeight, height) }
            return precise
        }
        guard let whole = CityBuilding(id: id, height: mapHeight ?? height, base: base, type: type, polygons: shape + other.shape),
              whole.area > area * 1.02 else { return self }
        return whole
    }

    var center: PlanePoint { Outline.center(pieces[0].outline) }

    var corners: Int { shape.reduce(0) { $0 + $1.reduce(0) { $0 + $1.count } } }

    var area: Double { pieces.reduce(0) { $0 + Outline.area($1.outline) } }

    // MARK: Murs mitoyens

    /// Mur repéré par ses deux bouts, à 30 cm près.
    struct WallKey: Hashable {
        private var a: SIMD2<Int32>, b: SIMD2<Int32>

        init(_ wall: (PlanePoint, PlanePoint)) {
            func grid(_ p: PlanePoint) -> SIMD2<Int32> { .init(Int32((p.x / 0.3).rounded()), Int32((p.y / 0.3).rounded())) }
            (a, b) = (grid(wall.0), grid(wall.1))
        }

        /// Le même mur vu depuis l'autre côté.
        var reversed: Self { var key = self; swap(&key.a, &key.b); return key }
    }

    /// Murs communs à deux voisins : comme en vrai, ils n'ont pas de fenêtres.
    /// Les voisins lisent leur mur commun en sens inverse ; deux volumes superposés le lisent dans le même sens.
    static func sharedWalls(_ buildings: some Collection<CityBuilding>) -> Set<WallKey> {
        let all = Set(buildings.flatMap { $0.pieces.flatMap { $0.walls.map(WallKey.init) } })
        return all.filter { all.contains($0.reversed) }
    }

    // MARK: Façade

    /// Couleur, tirée de la même façon que celle du volume simple.
    var tint: Int { Int(abs(id).truncatingRemainder(dividingBy: 4)) }

    /// La façade enveloppe le volume simple, toujours présent dessous : ainsi, un immeuble n'est jamais absent.
    static let skin = 0.35

    /// Épaisseur de l'habillage et plus petit décrochement dessiné, en mètres.
    /// La carte refuse parfois un contour pour un détail infime : on lui en propose alors un autre.
    static let outlines = [(skin: skin, detail: 0.4), (skin, 1.0), (0.2, 0.5), (0.5, 0.7), (0.12, 0.4)]

    /// Contour habillé, dont chaque mur se souvient de celui du plan.
    struct Skin {
        struct Wall { var line: (PlanePoint, PlanePoint), original: (PlanePoint, PlanePoint) }
        var outline: [PlanePoint]
        var walls: [Wall]
    }

    /// Deux façades voisines de même hauteur scintilleraient là où elles se touchent.
    /// Dans une rangée, une petite marche distingue aussi chaque maison.
    var facadeHeight: Double {
        if ["gabled", "hipped", "mansard"].contains(roof) { return Self.volumeTop(height) + 0.15 + Self.roofRise + Double(pick(3, salt: 4)) * 0.2 }
        return height + Self.skin + Double(pick(6, salt: 4)) * (design == .row || design == .townhouse ? 0.18 : 0.06)
    }

    /// Mapbox ouvre en vitrine le rez-de-chaussée de toute façade qui part du sol.
    /// Un peu plus haut, il dessine de vrais murs : on ne garde la vitrine que pour les commerces.
    var facadeBase: Double { base > 0 || hasShop || !hasWindows ? base : Self.plinth }

    static let plinth = 0.6

    /// Un grand bâtiment d'un seul niveau, parking ou auvent, a aussi des ouvertures : nu, il a l'air d'une dalle.
    var hasWindows: Bool { height - base > (area > 250 ? 2.4 : 3.5) && design != .shed }

    /// Bâtiments entièrement pris dans un autre au moins aussi haut : dessinés deux fois, leurs toits se mélangeraient.
    static func hidden(_ buildings: some Collection<CityBuilding>) -> Set<Double> {
        let size = 40.0
        func cell(_ p: PlanePoint) -> SIMD2<Int> { .init(Int((p.x / size).rounded(.down)), Int((p.y / size).rounded(.down))) }
        var places: [SIMD2<Int>: [CityBuilding]] = [:]
        for building in buildings {
            let box = Outline.Box(around: building.pieces.flatMap(\.outline)), a = cell(box.low), b = cell(box.high)
            for x in a.x...b.x { for y in a.y...b.y { places[.init(x, y), default: []].append(building) } }
        }
        return Set(buildings.filter { small in
            let center = small.center
            // Un peu rentrés, pour ne pas confondre un voisin avec un bâtiment englobé.
            let spots = small.pieces.flatMap(\.outline).map { $0 + (center - $0) * 0.08 } + [center]
            return (places[cell(center)] ?? []).contains { large in
                guard large.id != small.id, large.base <= small.base, large.height >= small.height,
                      large.area > small.area || large.area == small.area && large.id < small.id else { return false }
                return spots.allSatisfy { p in large.pieces.contains { Outline.contains(p, $0.outline) } }
            }
        }.map(\.id))
    }

    /// Hauteur du plus haut immeuble derrière chaque mur.
    static func wallHeights(_ buildings: some Collection<CityBuilding>) -> [WallKey: Double] {
        var heights: [WallKey: Double] = [:]
        for building in buildings {
            for wall in building.pieces.flatMap(\.walls) { heights[WallKey(wall), default: 0] = max(heights[WallKey(wall)] ?? 0, building.height) }
        }
        return heights
    }

    /// Un morceau agrandi, sauf du côté des coupes et des voisins au moins aussi hauts.
    func wrapped(_ piece: Piece, neighbours: [WallKey: Double], attempt: Int = 0) -> Skin {
        let (thickness, detail) = Self.outlines[min(attempt, Self.outlines.count - 1)]
        let ring = piece.outline, real = Set(piece.walls.map(WallKey.init))
        let growth = ring.indices.map { i -> Double in
            let key = WallKey((ring[i], ring[(i + 1) % ring.count]))
            return real.contains(key) && (neighbours[key.reversed] ?? 0) < height ? thickness : 0
        }
        let outline = Outline.grown(ring, by: growth)
        // Chaque côté garde le mur d'origine dont il vient.
        var sides = ring.indices.map { i -> (start: PlanePoint, wall: (PlanePoint, PlanePoint)?, length: Double) in
            let wall = (ring[i], ring[(i + 1) % ring.count])
            return (outline[i], real.contains(WallKey(wall)) ? wall : nil, (wall.1 - wall.0).length)
        }
        // La carte refuse en entier un immeuble aux décrochements minuscules : on les efface.
        var i = 0, kept = 0
        while kept < sides.count, sides.count > 4 {
            i %= sides.count
            let last = (i + sides.count - 1) % sides.count, a = sides[last].start, p = sides[i].start, b = sides[(i + 1) % sides.count].start
            let way = b - a, off = abs(way.x * (p.y - a.y) - way.y * (p.x - a.x)) / max(way.length, 0.01)
            if off < detail || (p - a).length < detail {
                if sides[i].length > sides[last].length { (sides[last].wall, sides[last].length) = (sides[i].wall, sides[i].length) }
                sides.remove(at: i)
                i = max(last - 1, 0)
                kept = 0
            } else {
                i += 1
                kept += 1
            }
        }
        let walls = sides.indices.compactMap { i in
            sides[i].wall.map { Skin.Wall(line: (sides[i].start, sides[(i + 1) % sides.count].start), original: $0) }
        }
        return Skin(outline: sides.map(\.start), walls: walls)
    }

    // MARK: Dessin

    enum Design: String, CaseIterable {
        /// Villa isolée, maison en rangée, maison de ville étroite, annexe ou garage.
        case house, row, townhouse, shed
        /// Immeuble ancien accolé, résidence, bureaux.
        case old, homes, office, tower, hall, civic
    }

    /// Tirage stable : un bâtiment garde toujours le même dessin.
    func pick(_ count: Int, salt: UInt64) -> Int { Self.pick(count, salt: salt, from: id) }

    private static func pick(_ count: Int, salt: UInt64, from id: Double) -> Int {
        var x = UInt64(abs(id)) &+ salt &* 0x9E37_79B9_7F4A_7C15
        x = (x ^ (x >> 30)) &* 0xBF58_476D_1CE4_E5B9
        x = (x ^ (x >> 27)) &* 0x94D0_49BB_1331_11EB
        return Int((x ^ (x >> 31)) % UInt64(count))
    }

    var design: Design { style?.design ?? guessedDesign(party: nil, isLively: false) }

    var hasShop: Bool { style?.hasShop ?? false }

    /// Le même tirage pour toute une rangée.
    private func pickForRow(_ count: Int, salt: UInt64) -> Int { Self.pick(count, salt: salt, from: style?.row ?? id) }

    /// Chaque bâtiment a un seul type de toit, qui dépend de sa forme. Mapbox dessine mal une pente sur un contour découpé.
    var roof: String {
        guard pieces.count == 1 else { return "flat" }
        if isSide { return pieces[0].outline.count <= 12 ? "parapet" : "flat" }
        let corners = pieces[0].outline.count
        switch design {
        case .house where isRectangular: return ["gabled", "hipped", "gabled"][pick(3, salt: 2)]
        case .civic where area < 900 && isRectangular: return "hipped"
        case .old where area < 500 && corners <= 6 && isRectangular: return ["mansard", "parapet"][pickForRow(2, salt: 2)]
        case .row where !facesStreet && isRectangular, .townhouse where !facesStreet && isRectangular: return "gabled"
        case .townhouse where isRectangular && pick(4, salt: 7) == 0: return "mansard"
        case .shed: return "flat"
        // Le rebord se referme mal sur les petits décrochements.
        default: return corners <= 12 ? "parapet" : "flat"
        }
    }

    /// Maison étroite d'une rangée : son toit en pente continue celui de ses voisines. Une rangée haute sur quatre garde ses toits plats.
    var wantsSharedRoof: Bool {
        guard style?.party != nil, pieces.count == 1, facesStreet else { return false }
        return design == .row || design == .townhouse && pickForRow(4, salt: 6) != 0
    }

    /// Hauteur d'un toit en pente : Mapbox place le faîte à la hauteur demandée et le bas de la pente 2,8 m dessous.
    static let roofRise = 2.8

    /// Haut du volume simple placé derrière la façade. Une pente doit démarrer plus haut, sinon il la traverse.
    static func volumeTop(_ height: Double) -> Double { height * 0.98 - 0.5 }

    /// Le contour remplit presque tout son rectangle, orienté selon son plus long mur.
    private var isRectangular: Bool {
        let ring = pieces[0].outline
        guard let i = ring.indices.max(by: { (ring[($0 + 1) % ring.count] - ring[$0]).length < (ring[($1 + 1) % ring.count] - ring[$1]).length }) else { return false }
        let side = ring[(i + 1) % ring.count] - ring[i], along = side * (1 / max(side.length, 0.01))
        return area > extent(along: along) * extent(along: PlanePoint(x: -along.y, y: along.x)) * 0.9
    }

    /// Une maison en rangée sur cinq a une cheminée, posée contre son mur mitoyen.
    var chimney: [PlanePoint]? {
        guard design == .row || design == .townhouse, hasFlatRoof, pick(5, salt: 13) == 0, let party = style?.party else { return nil }
        let across = PlanePoint(x: -party.y, y: party.x), center = center, width = extent(along: across)
        for side in [1.0, -1] {
            let spot = center + across * (side * (width / 2 - 1.3))
            let ring = [(-0.35, -0.6), (0.35, -0.6), (0.35, 0.6), (-0.35, 0.6)].map { spot + across * $0.0 + party * $0.1 }
            if ring.allSatisfy({ Outline.contains($0, pieces[0].outline) }) { return Outline.signedArea(ring) > 0 ? ring : ring.reversed() }
        }
        return nil
    }

    var hasFlatRoof: Bool { roof == "flat" || roof == "parapet" }

    var floors: Double {
        let floor = switch design { case .house, .row, .shed: 2.8; case .townhouse: 3.6; case .old: 3.8; case .homes: 3.2; case .office: 4.0; case .tower: 5.5; case .hall: 6.0; case .civic: 5.5 }
        return max(((height - base) / floor).rounded(), 1)
    }

    // MARK: Toits

    struct RoofItem { var model: String; var point: PlanePoint; var height: Double; var bearing: Double }

    /// Objets du toit : un seul d'habitude, plusieurs sur les très grands toits bas (gares, magasins, parkings), sinon vides.
    func roofItems(waterTanks: Bool) -> [RoofItem] {
        guard design == .hall, hasFlatRoof, pieces.count == 1, let main = pieces.first, Outline.area(main.outline) > 1200,
              let long = main.walls.max(by: { ($0.1 - $0.0).length < ($1.1 - $1.0).length }) else { return roofItem(waterTanks: waterTanks).map { [$0] } ?? [] }
        let side = long.1 - long.0, along = side * (1 / max(side.length, 0.01)), across = PlanePoint(x: -along.y, y: along.x)
        let center = Outline.center(main.outline), gap = 24.0, reach = min(Int(extent(along: along) / gap), 8)
        var items: [RoofItem] = []
        for i in -reach...reach {
            for j in -reach...reach where pick(5, salt: UInt64(100 + (i + 20) * 50 + j + 20)) < 2 {
                let p = center + along * (Double(i) * gap) + across * (Double(j) * gap)
                guard items.count < 12, [(7.0, 5.5), (7, -5.5), (-7, 5.5), (-7, -5.5)].allSatisfy({ Outline.contains(p + along * $0.0 + across * $0.1, main.outline) }) else { continue }
                items.append(RoofItem(model: "roof-unit", point: p, height: height, bearing: along.bearing - 90))
            }
        }
        return items
    }

    /// Ventilation ou réservoir posé sur les toits plats assez grands.
    func roofItem(waterTanks: Bool) -> RoofItem? {
        // Les très grands bâtiments et les édifices publics sont souvent des monuments, qui ont déjà leur vrai toit.
        guard hasFlatRoof, height > 9, design != .civic, pieces.count == 1, let main = pieces.first,
              170...1500 ~= Outline.area(main.outline),
              let long = main.walls.max(by: { ($0.1 - $0.0).length < ($1.1 - $1.0).length }) else { return nil }
        let center = Outline.center(main.outline), side = long.1 - long.0
        let along = side * (1 / max(side.length, 0.01)), across = PlanePoint(x: -along.y, y: along.x)
        // Il faut que l'objet tienne en entier sur le toit.
        for (a, b) in [(6.0, 4.5), (6, -4.5), (-6, 4.5), (-6, -4.5)] where !Outline.contains(center + along * a + across * b, main.outline) { return nil }
        let model: String
        switch pick(10, salt: 3) {
        case 3..<5: model = waterTanks ? "roof-tank" : "roof-unit"
        case 5..<7: model = "roof-unit"
        default: return nil
        }
        return RoofItem(model: model, point: center, height: height, bearing: along.bearing - 90)
    }
}

/// Géométrie des contours. Les anneaux ne répètent pas leur premier point.
enum Outline {
    static func signedArea(_ ring: [PlanePoint]) -> Double {
        var sum = 0.0
        for i in ring.indices { let a = ring[i], b = ring[(i + 1) % ring.count]; sum += a.x * b.y - b.x * a.y }
        return sum / 2
    }

    static func area(_ ring: [PlanePoint]) -> Double { abs(signedArea(ring)) }

    static func center(_ ring: [PlanePoint]) -> PlanePoint {
        guard let o = ring.first else { return .init(x: 0, y: 0) }
        var x = 0.0, y = 0.0, sum = 0.0
        for i in ring.indices {
            let a = ring[i] - o, b = ring[(i + 1) % ring.count] - o, k = a.x * b.y - b.x * a.y
            x += (a.x + b.x) * k; y += (a.y + b.y) * k; sum += k
        }
        return abs(sum) < 1e-9 ? o : o + PlanePoint(x: x / (3 * sum), y: y / (3 * sum))
    }

    static func contains(_ p: PlanePoint, _ ring: [PlanePoint]) -> Bool {
        var inside = false
        for i in ring.indices {
            let a = ring[i], b = ring[(i + 1) % ring.count]
            if (a.y > p.y) != (b.y > p.y), p.x < a.x + (p.y - a.y) / (b.y - a.y) * (b.x - a.x) { inside.toggle() }
        }
        return inside
    }

    /// Distance au contour, nulle à l'intérieur.
    static func distance(_ p: PlanePoint, _ ring: [PlanePoint]) -> Double {
        if contains(p, ring) { return 0 }
        return ring.indices.reduce(.infinity) { best, i in
            let a = ring[i], side = ring[(i + 1) % ring.count] - a, square = side.x * side.x + side.y * side.y
            let t = square < 1e-9 ? 0 : min(max(((p.x - a.x) * side.x + (p.y - a.y) * side.y) / square, 0), 1)
            return min(best, (p - (a + side * t)).length)
        }
    }

    /// Réunit des formes qui se chevauchent ou se touchent.
    static func union(_ polygons: [[[PlanePoint]]]) -> [[[PlanePoint]]] {
        guard polygons.count > 1, let origin = polygons.first?.first?.first else { return polygons }
        let path = polygons.map { rings -> CGPath in
            let path = CGMutablePath()
            for ring in rings {
                path.addLines(between: ring.map { CGPoint(x: $0.x - origin.x, y: $0.y - origin.y) })
                path.closeSubpath()
            }
            return path.normalized(using: .evenOdd)
        }.reduce(CGMutablePath() as CGPath) { $0.union($1) }
        var rings: [[PlanePoint]] = []
        path.applyWithBlock { element in
            switch element.pointee.type {
            case .moveToPoint: rings.append([PlanePoint(x: element.pointee.points[0].x + origin.x, y: element.pointee.points[0].y + origin.y)])
            case .addLineToPoint: rings[rings.count - 1].append(PlanePoint(x: element.pointee.points[0].x + origin.x, y: element.pointee.points[0].y + origin.y))
            default: break
            }
        }
        // Les raccords laissent parfois de minuscules trous ou éclats.
        let kept = rings.map { simplified($0) }.filter { $0.count > 2 && area($0) > 1 }.sorted { area($0) > area($1) }
        var result: [[[PlanePoint]]] = []
        for ring in kept {
            let depth = kept.filter { area($0) > area(ring) && contains(ring[0], $0) }.count
            if depth % 2 == 0 {
                result.append([ring])
            } else if let owner = result.lastIndex(where: { contains(ring[0], $0[0]) }) {
                result[owner].append(ring)
            }
        }
        return result
    }

    /// Retire les points inutiles, à moins de 15 cm de la ligne droite entre leurs voisins.
    static func simplified(_ ring: [PlanePoint]) -> [PlanePoint] {
        var points = ring, i = 0
        while points.count > 3, i < points.count {
            let a = points[(i + points.count - 1) % points.count], p = points[i], b = points[(i + 1) % points.count]
            let side = b - a, length = side.length
            let distance = length < 0.01 ? (p - a).length : abs(side.x * (p.y - a.y) - side.y * (p.x - a.x)) / length
            if distance < 0.15 { points.remove(at: i) } else { i += 1 }
        }
        return points
    }

    /// Partie d'un contour située dans un rectangle.
    static func clipped(_ ring: [PlanePoint], to box: Box) -> [PlanePoint] {
        box.sides.reduce(ring) { ring, side in
            var kept: [PlanePoint] = []
            for i in ring.indices {
                let a = ring[i], b = ring[(i + 1) % ring.count], (da, db) = (side(a), side(b))
                if da >= 0 { kept.append(a) }
                if (da >= 0) != (db >= 0) { kept.append(a + (b - a) * (da / (da - db))) }
            }
            return kept
        }
    }

    /// Même découpe pour un seul mur.
    static func clipped(_ wall: (PlanePoint, PlanePoint), to box: Box) -> (PlanePoint, PlanePoint)? {
        var (a, b) = wall
        for side in box.sides {
            let (da, db) = (side(a), side(b))
            if da < 0, db < 0 { return nil }
            let crossing = a + (b - a) * (da / (da - db))
            if da < 0 { a = crossing } else if db < 0 { b = crossing }
        }
        return (a, b)
    }

    /// Rectangle aligné sur les axes.
    struct Box {
        var low: PlanePoint, high: PlanePoint

        /// Distance à chaque bord, positive à l'intérieur.
        var sides: [(PlanePoint) -> Double] {
            [{ $0.x - low.x }, { high.x - $0.x }, { $0.y - low.y }, { high.y - $0.y }]
        }

        init(low: PlanePoint, high: PlanePoint) { (self.low, self.high) = (low, high) }

        init(around points: [PlanePoint]) {
            low = PlanePoint(x: points.map(\.x).min() ?? 0, y: points.map(\.y).min() ?? 0)
            high = PlanePoint(x: points.map(\.x).max() ?? 0, y: points.map(\.y).max() ?? 0)
        }

        func widened(by margin: Double) -> Box {
            let step = PlanePoint(x: margin, y: margin)
            return Box(low: low - step, high: high + step)
        }

        func contains(_ p: PlanePoint) -> Bool { low.x...high.x ~= p.x && low.y...high.y ~= p.y }

        func contains(_ other: Box) -> Bool {
            other.low.x >= low.x && other.high.x <= high.x && other.low.y >= low.y && other.high.y <= high.y
        }
    }

    /// Pousse chaque côté vers l'extérieur, de sa propre distance.
    static func grown(_ ring: [PlanePoint], by distances: [Double]) -> [PlanePoint] {
        let turn = signedArea(ring) > 0 ? 1.0 : -1.0, n = ring.count
        return ring.indices.map { i in
            let before = (i + n - 1) % n, p = ring[i], u = p - ring[before], v = ring[(i + 1) % n] - p
            guard u.length > 0.01, v.length > 0.01 else { return p }
            let a = PlanePoint(x: u.y, y: -u.x) * (turn / u.length), b = PlanePoint(x: v.y, y: -v.x) * (turn / v.length)
            let (da, db) = (distances[before], distances[i]), sine = a.x * b.y - a.y * b.x
            // Côtés presque alignés : leur croisement serait trop loin.
            guard abs(sine) > 0.2 else { return p + a * (da / 2) + b * (db / 2) }
            let move = PlanePoint(x: (da * b.y - db * a.y) / sine, y: (db * a.x - da * b.x) / sine)
            return move.length > 1.5 ? p + move * (1.5 / move.length) : p + move
        }
    }

    /// Mapbox ne sait pas dessiner les façades d'un bâtiment avec cour : on le coupe en morceaux qui se touchent.
    static func withoutHoles(_ rings: [[PlanePoint]]) -> [CityBuilding.Piece] {
        var cut = 0
        let marked = rings.map { $0.map { Corner(point: $0, cut: nil) } }
        return split(marked, cut: &cut, depth: 0).map { ring in
            let walls = ring.indices.compactMap { i -> (PlanePoint, PlanePoint)? in
                let a = ring[i], b = ring[(i + 1) % ring.count]
                return a.cut != nil && a.cut == b.cut ? nil : (a.point, b.point)
            }
            return .init(outline: ring.map(\.point), walls: walls)
        }
    }

    private struct Corner { var point: PlanePoint; var cut: Int? }

    private static func split(_ rings: [[Corner]], cut: inout Int, depth: Int) -> [[Corner]] {
        guard let outer = rings.first else { return [] }
        guard rings.count > 1, depth < 24 else { return [signedArea(outer.map(\.point)) > 0 ? outer : outer.reversed()] }
        let hole = rings[1].map(\.point), all = outer.map(\.point)
        let width = all.map(\.x).max()! - all.map(\.x).min()!, depthY = all.map(\.y).max()! - all.map(\.y).min()!
        let vertical = width > depthY
        func across(_ p: PlanePoint) -> Double { vertical ? p.x : p.y }
        func along(_ p: PlanePoint) -> Double { vertical ? p.y : p.x }
        // La ligne de coupe traverse la cour, sans passer exactement par un coin.
        var line = (hole.map(across).min()! + hole.map(across).max()!) / 2
        while rings.contains(where: { $0.contains { abs(across($0.point) - line) < 1e-4 } }) { line += 3.7e-4 }
        cut += 1

        // Contour à gauche, cours à droite : l'intérieur est toujours du même côté du trait.
        struct Node { var corner: Corner; var side: Bool; var next = 0; var pair = -1 }
        var nodes: [Node] = [], crossings: [Int] = []
        for (r, ring) in rings.enumerated() {
            let oriented = (signedArea(ring.map(\.point)) > 0) == (r == 0) ? ring : ring.reversed()
            let first = nodes.count
            for i in oriented.indices {
                let a = oriented[i], b = oriented[(i + 1) % oriented.count], sideA = across(a.point) > line
                nodes.append(Node(corner: a, side: sideA))
                if sideA != (across(b.point) > line) {
                    let t = (line - across(a.point)) / (across(b.point) - across(a.point))
                    crossings.append(nodes.count)
                    nodes.append(Node(corner: Corner(point: a.point + (b.point - a.point) * t, cut: cut), side: sideA))
                }
            }
            for i in first..<nodes.count { nodes[i].next = i + 1 < nodes.count ? i + 1 : first }
        }
        crossings.sort { along(nodes[$0].corner.point) < along(nodes[$1].corner.point) }
        for i in stride(from: 0, to: crossings.count - 1, by: 2) {
            nodes[crossings[i]].pair = crossings[i + 1]
            nodes[crossings[i + 1]].pair = crossings[i]
        }

        var loops: [[Corner]] = [], seen = Set<Int>()
        for start in nodes.indices where nodes[start].pair < 0 && !seen.contains(start) {
            var loop: [Corner] = [], i = start
            repeat {
                seen.insert(i)
                loop.append(nodes[i].corner)
                i = nodes[i].next
                if nodes[i].pair >= 0 {
                    loop.append(nodes[i].corner)
                    i = nodes[i].pair
                    loop.append(nodes[i].corner)
                    i = nodes[i].next
                }
            } while i != start && loop.count <= nodes.count * 2
            if loop.count > 2 { loops.append(loop) }
        }
        let outers = loops.filter { signedArea($0.map(\.point)) > 0 }, holes = loops.filter { signedArea($0.map(\.point)) < 0 }
        return outers.flatMap { outer -> [[Corner]] in
            let ring = outer.map(\.point)
            return split([outer] + holes.filter { contains($0[0].point, ring) }, cut: &cut, depth: depth + 1)
        }
    }
}
