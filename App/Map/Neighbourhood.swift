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

/// Toit à deux pans commun à deux ou trois maisons étroites d'une rangée, faîte le long de la rue.
/// Seule, chacune aurait un pignon pointu face à la rue : Mapbox met toujours le faîte dans la longueur.
/// Les murs des maisons s'arrêtent sous la pente, et le toit les couvre en entier : jamais deux toits mélangés.
struct SharedRoof {
    var members: Set<Double>
    var outline: [PlanePoint]
    /// Haut des murs et faîte.
    var eaves: Double, height: Double
    var tint: Int
    var chimneys: [[PlanePoint]] = []

    /// Maisons alignées, mesurées le long de la rue (x) et vers le jardin (y).
    private struct Run {
        var party: PlanePoint
        var houses: [CityBuilding]
        var box: Outline.Box
        var low: Double, high: Double

        init(party: PlanePoint, houses: [CityBuilding], box: Outline.Box, low: Double, high: Double) {
            (self.party, self.houses, self.box, self.low, self.high) = (party, houses, box, low, high)
        }

        init(_ house: CityBuilding, party: PlanePoint) {
            self.init(party: party, houses: [house], box: SharedRoof.box(house, party), low: house.height, high: house.height)
        }
    }

    private static func box(_ building: CityBuilding, _ party: PlanePoint) -> Outline.Box {
        let street = party.turned
        return .init(around: building.pieces[0].outline.map { PlanePoint(x: $0.x * street.x + $0.y * street.y, y: $0.x * party.x + $0.y * party.y) })
    }

    static func over(_ buildings: some Collection<CityBuilding>) -> [SharedRoof] {
        let houses = buildings.filter(\.wantsSharedRoof)
        return Dictionary(grouping: houses) { $0.style!.row }.values.flatMap { row -> [SharedRoof] in
            // Une rangée fait parfois le tour du pâté : on part d'une maison et on cherche ses voisines des deux côtés.
            var left = row.sorted { $0.id < $1.id }, roofs: [SharedRoof] = []
            while let first = left.popLast() {
                let party = first.style!.party!
                var before: [CityBuilding] = [], after = Run(first, party: party), edge = after
                while let i = left.indices.first(where: { adding(left[$0], to: after) != nil }) {
                    after = adding(left.remove(at: i), to: after)!
                }
                while let i = left.indices.first(where: { adding(edge.houses[0], to: Run(left[$0], party: party)) != nil }) {
                    edge = Run(left.remove(at: i), party: party)
                    before.insert(edge.houses[0], at: 0)
                }
                roofs += split(before + after.houses, party: party)
            }
            return roofs
        }
    }

    /// Le toit s'arrête dès qu'une maison est décalée ou d'une autre hauteur.
    /// Un côté doit être aligné ; de l'autre, une annexe peut dépasser : plate, elle reste sous le bas de la pente.
    private static func adding(_ house: CityBuilding, to run: Run) -> Run? {
        guard let other = house.style?.party, abs(other.x * run.party.x + other.y * run.party.y) > 0.99 else { return nil }
        let next = box(house, run.party), (low, high) = (min(run.low, house.height), max(run.high, house.height))
        let front = abs(next.low.y - run.box.low.y), back = abs(next.high.y - run.box.high.y)
        guard abs(next.low.x - run.box.high.x) < 0.8, min(front, back) < 1.2, max(front, back) < 7, high - low < 1.6 else { return nil }
        return Run(party: run.party, houses: run.houses + [house],
                   box: .init(low: .init(x: run.box.low.x, y: max(run.box.low.y, next.low.y)), high: .init(x: next.high.x, y: min(run.box.high.y, next.high.y))),
                   low: low, high: high)
    }

    /// Une vraie rue n'a pas un seul long toit : on change de teinte toutes les deux ou trois maisons.
    private static func split(_ houses: [CityBuilding], party: PlanePoint) -> [SharedRoof] {
        var groups: [Run] = [], current: Run?
        for house in houses {
            let group = current.flatMap { adding(house, to: $0) } ?? Run(house, party: party)
            current = group
            if group.houses.count >= 2 + house.pick(2, salt: 20), roof(group, tint: 0) != nil { groups.append(group); current = nil }
        }
        // Les dernières maisons rejoignent le toit d'à côté si elles ne peuvent pas en porter un.
        if let rest = current {
            if roof(rest, tint: 0) != nil { groups.append(rest) } else if let last = groups.last,
                let longer = rest.houses.reduce(last as Run?, { run, house in run.flatMap { adding(house, to: $0) } }) {
                groups[groups.count - 1] = longer
            }
        }
        var tint = houses[0].tint
        return groups.enumerated().compactMap { i, group in
            if i > 0 { tint = (tint + 1 + group.houses[0].pick(3, salt: 11)) % 4 }
            return roof(group, tint: tint)
        }
    }

    private static func roof(_ run: Run, tint: Int) -> SharedRoof? {
        let box = run.box, width = box.high.x - box.low.x, depth = box.high.y - box.low.y
        guard width > depth * 1.05, depth > 6 else { return nil }
        let street = run.party.turned
        func ring(_ low: PlanePoint, _ high: PlanePoint) -> [PlanePoint] {
            let corners = [(low.x, low.y), (high.x, low.y), (high.x, high.y), (low.x, high.y)].map { street * $0.0 + run.party * $0.1 }
            return Outline.signedArea(corners) > 0 ? corners : corners.reversed()
        }
        // Le toit ne doit jamais flotter au-dessus d'un vide, ni une maison en dépasser.
        let outline = ring(box.low, box.high)
        let covered = run.houses.reduce(0) { sum, house in
            sum + Outline.area(Outline.clipped(house.pieces[0].outline.map { PlanePoint(x: $0.x * street.x + $0.y * street.y, y: $0.x * run.party.x + $0.y * run.party.y) }, to: box))
        }
        guard covered > width * depth * 0.9 else { return nil }
        let step = Double(run.houses[0].pick(3, salt: 12)) * 0.25, eaves = CityBuilding.volumeTop(run.high) + 0.4 + step
        let middle = (box.low.y + box.high.y) / 2
        let chimneys = run.houses.filter { $0.pick(3, salt: 13) == 0 }.map { house in
            let x = max(self.box(house, run.party).low.x, box.low.x) + 0.5
            return ring(.init(x: x, y: middle + 0.4), .init(x: x + 0.7, y: middle + 1.6))
        }
        return SharedRoof(members: Set(run.houses.map(\.id)), outline: outline, eaves: eaves, height: eaves + CityBuilding.roofRise, tint: tint, chimneys: chimneys)
    }
}
