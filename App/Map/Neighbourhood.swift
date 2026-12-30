import Foundation

/// Allure d'un bâtiment, déduite de sa forme et de ses voisins. Choisie une fois, elle ne change plus.
struct BuildingStyle: Equatable {
    var design: CityBuilding.Design
    /// Rangée de bâtiments accolés de même hauteur : ils partagent le même toit.
    var row: Double
    /// Direction des murs mitoyens, s'il y en a.
    var party: PlanePoint?
    var hasShop = false
}

/// Reconnaît villas, rangées, maisons de ville, immeubles et annexes.
///
/// La carte dit rarement ce qu'est un bâtiment : à Bruxelles, neuf fois sur dix, seulement « building ».
/// Sa largeur, sa hauteur, ses murs mitoyens et les commerces à son pied en disent bien plus.
enum Neighbourhood {
    /// Mur commun, même sur une partie de sa longueur.
    private struct Contact { var other: Double; var direction: PlanePoint; var length: Double }

    private struct Cell: Hashable {
        var x: Int, y: Int

        init(_ p: PlanePoint, size: Double) { (x, y) = (Int((p.x / size).rounded(.down)), Int((p.y / size).rounded(.down))) }
    }

    /// Donne une allure aux bâtiments qui n'en ont pas encore. `shops` : commerces indiqués par la carte.
    static func styled(_ buildings: [Double: CityBuilding], shops: [PlanePoint]) -> [Double: CityBuilding] {
        let fresh = buildings.values.filter { $0.style == nil }.sorted { $0.id < $1.id }
        guard !fresh.isEmpty else { return buildings }
        let area = Outline.Box(around: fresh.flatMap { $0.pieces.flatMap(\.outline) }).widened(by: 20)
        let near = buildings.values.filter { area.contains($0.center) }
        let contacts = contacts(of: fresh, among: near)
        let withShop = owners(of: shops.filter(area.contains), among: near)
        let rows = rows(of: fresh, contacts: contacts, in: buildings)
        let lively = liveliness(of: near, withShop: withShop)

        var result = buildings
        for building in fresh {
            let party = contacts[building.id]?.max { $0.length < $1.length }?.direction
            let design = building.guessedDesign(party: party, isLively: lively.contains(Cell(building.center, size: 150)))
            result[building.id]?.style = BuildingStyle(
                design: design, row: rows[building.id] ?? building.id, party: party,
                // Un étage entier de vitrines n'a de sens que s'il y a quelque chose au-dessus.
                hasShop: design != .shed && building.height > 6 && withShop.contains(building.id))
        }
        return result
    }

    private static func contacts(of fresh: [CityBuilding], among near: [CityBuilding]) -> [Double: [Contact]] {
        let size = 12.0
        func cells(_ wall: (PlanePoint, PlanePoint)) -> Set<Cell> {
            let side = wall.1 - wall.0, steps = max(Int(side.length / 5), 1)
            return Set((0...steps).map { Cell(wall.0 + side * (Double($0) / Double(steps)), size: size) })
        }
        var walls: [(id: Double, a: PlanePoint, b: PlanePoint)] = [], places: [Cell: [Int]] = [:]
        // Une annexe collée à une villa n'en fait pas une maison mitoyenne.
        for building in near where !building.isAnnex {
            for wall in building.pieces.flatMap(\.walls) where (wall.1 - wall.0).length > 2 {
                for cell in cells(wall) { places[cell, default: []].append(walls.count) }
                walls.append((building.id, wall.0, wall.1))
            }
        }
        var found: [Double: [Contact]] = [:]
        for building in fresh {
            for wall in building.pieces.flatMap(\.walls) where (wall.1 - wall.0).length > 2 {
                let length = (wall.1 - wall.0).length, along = (wall.1 - wall.0) * (1 / length)
                var tried: Set<Int> = []
                for cell in cells(wall) {
                    // Le mur d'en face peut tomber juste de l'autre côté d'une case.
                    for x in -1...1 { for y in -1...1 {
                        var next = cell
                        next.x += x; next.y += y
                        for i in places[next] ?? [] where walls[i].id != building.id && tried.insert(i).inserted {
                            let a = walls[i].a - wall.0, b = walls[i].b - wall.0
                            let (da, db) = (along.x * a.y - along.y * a.x, along.x * b.y - along.y * b.x)
                            guard abs(da) < 0.6, abs(db) < 0.6 else { continue }
                            let (ta, tb) = (along.x * a.x + along.y * a.y, along.x * b.x + along.y * b.y)
                            let overlap = min(max(ta, tb), length) - max(min(ta, tb), 0)
                            if overlap > 2 { found[building.id, default: []].append(Contact(other: walls[i].id, direction: along, length: overlap)) }
                        }
                    } }
                }
            }
        }
        return found
    }

    /// Bâtiment le plus proche de chaque commerce, à 6 m au plus.
    private static func owners(of shops: [PlanePoint], among near: [CityBuilding]) -> Set<Double> {
        let size = 60.0
        var places: [Cell: [CityBuilding]] = [:]
        for building in near where !building.isAnnex { places[Cell(building.center, size: size), default: []].append(building) }
        return Set(shops.compactMap { shop -> Double? in
            let middle = Cell(shop, size: size)
            var best: (id: Double, distance: Double)?
            for x in -1...1 { for y in -1...1 {
                var cell = middle
                cell.x += x; cell.y += y
                for building in places[cell] ?? [] {
                    let distance = building.pieces.map { Outline.distance(shop, $0.outline) }.min() ?? .infinity
                    if distance < 6, distance < best?.distance ?? .infinity { best = (building.id, distance) }
                }
            } }
            return best?.id
        })
    }

    /// Bâtiments accolés dont la hauteur se ressemble. Une rangée déjà dessinée accueille ses nouveaux voisins.
    private static func rows(of fresh: [CityBuilding], contacts: [Double: [Contact]], in buildings: [Double: CityBuilding]) -> [Double: Double] {
        var rows: [Double: Double] = [:]
        for first in fresh where rows[first.id] == nil {
            var group: [Double] = [], next = [first.id], seen: Set = [first.id], existing: Double?
            while let id = next.popLast() {
                group.append(id)
                guard let building = buildings[id] else { continue }
                for contact in contacts[id] ?? [] where !seen.contains(contact.other) {
                    guard let other = buildings[contact.other], abs(other.height - building.height) < 3 else { continue }
                    seen.insert(contact.other)
                    if let style = other.style { existing = min(existing ?? style.row, style.row) } else { next.append(contact.other) }
                }
            }
            let row = existing ?? group.min() ?? first.id
            for id in group { rows[id] = row }
        }
        return rows
    }

    /// Pâtés de maisons où un bâtiment sur quatre au moins abrite un commerce.
    private static func liveliness(of near: [CityBuilding], withShop: Set<Double>) -> Set<Cell> {
        let blocks = Dictionary(grouping: near.filter { !$0.isAnnex }) { Cell($0.center, size: 150) }
        return Set(blocks.filter { _, block in block.filter { withShop.contains($0.id) }.count * 4 >= block.count }.keys)
    }
}

extension CityBuilding {
    /// Garage, abri ou petite extension basse.
    var isAnnex: Bool {
        if ["garage", "garages", "shed", "carport", "greenhouse", "roof", "hut"].contains(type) { return height < 5 }
        return height - base <= 3.6 && area < 60
    }

    /// Longueur du bâtiment dans une direction.
    func extent(along direction: PlanePoint) -> Double {
        let spots = pieces.flatMap(\.outline).map { $0.x * direction.x + $0.y * direction.y }
        return (spots.max() ?? 0) - (spots.min() ?? 0)
    }

    /// `party` : direction des murs mitoyens. `isLively` : quartier commerçant.
    func guessedDesign(party: PlanePoint?, isLively: Bool) -> Design {
        if isAnnex { return .shed }
        switch type {
        case "church", "cathedral", "chapel", "mosque", "synagogue", "temple", "school", "university", "college",
             "public", "government", "civic", "museum", "train_station", "hospital", "kindergarten":
            return .civic
        case "industrial", "warehouse", "hangar", "garage", "garages", "parking", "greenhouse":
            return .hall
        case "supermarket" where height < 14, "retail" where height < 14 && area > 400:
            return .hall
        case "house", "detached", "terrace", "semidetached_house", "farm", "cabin", "bungalow":
            return party == nil ? .house : height < 10 ? .row : .townhouse
        case "apartments", "residential", "dormitory":
            if height < 32 { return party == nil || area > 400 ? .homes : .old }
            return .homes
        case "office", "commercial", "hotel":
            if height > 10 { return height > 60 ? .tower : .office }
        default: break
        }
        if height > 60 { return .tower }
        if height > 32 { return isLively ? .office : .homes }
        // Façade sur rue : la largeur entre les deux murs mitoyens.
        let front = party.map { extent(along: $0.turned) }
        if height < 10 {
            if area < 260 { return party == nil ? .house : .row }
            // Assez grand pour plusieurs logements, pas pour un hangar.
            return area < 600 ? .homes : .hall
        }
        if let front, front < 9.5, height < 19, area < 300 { return .townhouse }
        if area > 1400 { return isLively ? .office : .homes }
        return party == nil ? .homes : .old
    }

    /// Mapbox pose toujours le faîte dans la longueur : ici, il tomberait face à la rue au lieu de la suivre.
    var facesStreet: Bool {
        guard let party = style?.party else { return false }
        return extent(along: party) > extent(along: party.turned)
    }
}

/// Toit à deux pans posé sur deux ou trois maisons d'une rangée, faîte le long de la rue.
/// Un toit pour une seule maison étroite aurait son faîte dans l'autre sens : Mapbox le met toujours dans la longueur.
struct SharedRoof {
    var members: Set<Double>
    var outline: [PlanePoint]
    var base: Double, height: Double
    var tint: Int
    fileprivate var party: PlanePoint
    /// Dans le repère de la rue : le long de la façade (x) et vers le jardin (y).
    fileprivate var box: Outline.Box
    var details: [Detail] = []

    /// Cheminée ou lucarne.
    struct Detail { var outline: [PlanePoint]; var base: Double, height: Double; var tint: Int }

    /// Une cheminée pour une maison sur trois, une lucarne pour une sur quatre : toujours les mêmes pour une maison donnée.
    fileprivate mutating func dress(_ houses: [CityBuilding]) {
        let street = party.turned, depth = box.high.y - box.low.y, ridge = min(depth * Self.slope, 1.6)
        func block(_ x: Double, _ y: Double, _ width: Double, _ length: Double, rise: Double, tint: Int) -> Detail {
            let corners = [(x, y), (x + width, y), (x + width, y + length), (x, y + length)].map { street * $0.0 + party * $0.1 }
            return Detail(outline: Outline.signedArea(corners) > 0 ? corners : corners.reversed(), base: base, height: height + rise, tint: tint)
        }
        for house in houses where members.contains(house.id) {
            let own = Outline.Box(around: SharedRoof.flat(house, party: party)), width = own.high.x - own.low.x
            guard width > 4 else { continue }
            if house.pick(3, salt: 13) == 0 {
                details.append(block(own.low.x + 0.3, box.low.y + depth * 0.56, 0.6, 0.9, rise: ridge + 0.6, tint: house.tint))
            }
            if house.pick(4, salt: 14) == 0 {
                // Des deux côtés : la carte ne dit pas lequel donne sur la rue.
                let x = (own.low.x + own.high.x) / 2 - 0.7, rise = ridge * 0.75
                for y in [box.low.y + depth * 0.14, box.high.y - depth * 0.14 - 1.5] { details.append(block(x, y, 1.4, 1.5, rise: rise, tint: house.tint)) }
            }
        }
    }

    /// Hauteur du faîte par mètre de profondeur, telle que Mapbox la dessine.
    private static let slope = 0.12

    /// Maisons alignées en cours de réunion, mesurées le long de la rue (x) et vers le jardin (y).
    fileprivate struct Run {
        var party: PlanePoint
        var houses: [CityBuilding]
        var box: Outline.Box
        var low: Double, high: Double
    }

    /// Longueur et profondeur d'une maison dans le repère de la rue.
    fileprivate static func flat(_ building: CityBuilding, party: PlanePoint) -> [PlanePoint] {
        let street = party.turned
        return building.pieces[0].outline.map { PlanePoint(x: $0.x * street.x + $0.y * street.y, y: $0.x * party.x + $0.y * party.y) }
    }

    /// Les rangées s'arrêtent aux virages, aux décalages et aux changements de hauteur.
    static func over(_ buildings: some Collection<CityBuilding>) -> [SharedRoof] {
        let houses = buildings.filter { $0.style?.party != nil && $0.pieces.count == 1 && $0.wantsSharedRoof }
        return Dictionary(grouping: houses) { $0.style!.row }.values.flatMap { row -> [SharedRoof] in
            var left = row.sorted { $0.id < $1.id }, roofs: [SharedRoof] = []
            while let first = left.popLast() {
                let party = first.style!.party!
                var run = Run(party: party, houses: [first], box: .init(around: flat(first, party: party)), low: first.height, high: first.height)
                while let (i, longer) = left.indices.lazy.compactMap({ i in run.adding(left[i]).map { (i, $0) } }).first {
                    run = longer
                    left.remove(at: i)
                }
                roofs += run.split()
            }
            return roofs
        }
    }
}

private extension SharedRoof.Run {
    /// La rangée allongée d'une maison, si elle la prolonge vraiment.
    func adding(_ house: CityBuilding) -> Self? {
        guard let other = house.style?.party, abs(other.x * party.x + other.y * party.y) > 0.99 else { return nil }
        let next = Outline.Box(around: SharedRoof.flat(house, party: party))
        let touches = abs(next.low.x - box.high.x) < 1 || abs(box.low.x - next.high.x) < 1
        let isAligned = abs(next.low.y - box.low.y) < 1.5 || abs(next.high.y - box.high.y) < 1.5
        let (low, high) = (min(low, house.height), max(high, house.height))
        let (front, back) = (max(box.low.y, next.low.y), min(box.high.y, next.high.y))
        guard touches, isAligned, high - low < 1.2, back - front > 5 else { return nil }
        let whole = Outline.Box(low: PlanePoint(x: min(box.low.x, next.low.x), y: front), high: PlanePoint(x: max(box.high.x, next.high.x), y: back))
        return .init(party: party, houses: houses + [house], box: whole, low: low, high: high)
    }

    /// Une vraie rue n'a pas un seul long toit : on change de teinte et un peu de hauteur toutes les deux ou trois maisons.
    func split() -> [SharedRoof] {
        guard var roof = roof else { return [] }
        let party = party
        let ordered = houses.sorted { Outline.Box(around: SharedRoof.flat($0, party: party)).low.x < Outline.Box(around: SharedRoof.flat($1, party: party)).low.x }
        var groups: [Self] = [], current: Self?
        for house in ordered {
            current = current.map { $0.adding(house) ?? $0 } ?? Self(party: party, houses: [house], box: .init(around: SharedRoof.flat(house, party: party)),
                                                                     low: house.height, high: house.height)
            if let group = current, group.houses.count >= 2 + ordered[0].pick(2, salt: UInt64(20 + groups.count)), group.roof != nil {
                groups.append(group)
                current = nil
            }
        }
        // La dernière maison, seule, rejoint le toit d'à côté.
        if let rest = current {
            if rest.roof != nil { groups.append(rest) } else if let last = groups.popLast() {
                groups.append(rest.houses.reduce(last) { $0.adding($1) ?? $0 })
            }
        }
        let parts = groups.compactMap(\.roof)
        // Si le découpage laisse une maison sans toit, on garde le toit commun.
        guard Set(parts.flatMap(\.members)) == roof.members else { roof.dress(ordered); return [roof] }
        var tint = ordered[0].tint
        return parts.enumerated().map { i, part in
            var part = part
            let lead = ordered.first { part.members.contains($0.id) }!
            if i > 0 { tint = (tint + 1 + lead.pick(3, salt: 11)) % 4 }
            part.tint = tint
            part.height += Double(lead.pick(3, salt: 12)) * 0.3
            part.dress(ordered)
            return part
        }
    }

    var roof: SharedRoof? {
        let width = box.high.x - box.low.x, depth = box.high.y - box.low.y
        guard width > depth * 1.05, depth > 5 else { return nil }
        // Le toit ne doit jamais flotter au-dessus d'un vide.
        let covered = houses.reduce(0) { $0 + Outline.area(Outline.clipped(SharedRoof.flat($1, party: party), to: box)) }
        guard covered > width * depth * 0.9 else { return nil }
        let street = party.turned
        let corners = [(box.low.x, box.low.y), (box.high.x, box.low.y), (box.high.x, box.high.y), (box.low.x, box.high.y)]
            .map { street * $0.0 + party * $0.1 }
        return SharedRoof(
            members: Set(houses.map(\.id)), outline: Outline.signedArea(corners) > 0 ? corners : corners.reversed(),
            base: low, height: high + CityBuilding.skin + 0.2, tint: houses[0].roofTint, party: party, box: box)
    }
}
