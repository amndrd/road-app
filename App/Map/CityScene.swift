@_spi(Experimental) import MapboxMaps // pour les modèles 3D des toits
import UIKit

/// Donne des façades, des toits et des couleurs aux bâtiments, dans toutes les villes.
///
/// Mapbox ne fournit des façades que dans quelques villes. On les fabrique donc à partir des bâtiments ordinaires :
/// un contour, plus un trait par mur. La carte les demande carré par carré et chacun n'est envoyé qu'une fois,
/// sinon l'image se fige à chaque mise à jour.
@MainActor
final class CityScene {
    enum ID {
        static let city = "city", facades = "city-facades", roofs = "city-roofs", landmarks = "city-landmarks"
    }

    /// En dessous, on voit la ville de trop loin pour distinguer les fenêtres.
    nonisolated static let minimumZoom = 15
    private static let roofModels = ["roof-garden", "roof-unit", "roof-tank"]

    private let map: MapboxMap
    private let plane: LocalPlane
    /// Carrés demandés par la carte, avec les bâtiments déjà envoyés.
    private var tiles: [CityTile: [Double: CityBuilding]] = [:]
    private var hidden: Set<Double> = []
    /// Tous les immeubles déjà lus, pour remplir un nouveau carré sans relire la carte.
    private var known: [Double: CityBuilding] = [:]
    private var lastQuery = Date.distantPast
    /// La carte a reçu de nouvelles données, ou demandé un nouveau carré.
    private var hasNewData = true
    private var hasNewTile = false
    private var isBusy = false
    private var isWaiting = false

    init(map: MapboxMap, plane: LocalPlane) throws {
        self.map = map
        self.plane = plane
        for name in Self.roofModels {
            if let url = Bundle.main.url(forResource: name, withExtension: "glb") {
                try map.addStyleModel(modelId: name, modelUri: url.absoluteString)
            }
        }
        let zoom = UInt8(Self.minimumZoom)
        try map.addSource(CustomGeometrySource(id: ID.city, options: CustomGeometrySourceOptions(
            fetchTileFunction: { [weak self] id in Task { @MainActor in self?.open(CityTile(id)) } },
            // La carte annule aussi des carrés qu'elle affiche encore : `forgetFarTiles` s'en charge à sa place.
            cancelTileFunction: { _ in },
            minZoom: zoom, maxZoom: zoom + 1,
            tileOptions: TileOptions(tolerance: 0, tileSize: 512, buffer: 128, clip: false, wrap: false))))
        // Mapbox n'accepte pas de modèles 3D dans les carrés : les objets des toits ont leur propre source, légère.
        var roofs = GeoJSONSource(id: ID.roofs)
        roofs.data = .featureCollection(FeatureCollection(features: []))
        try map.addSource(roofs)
        try map.addSource(withId: ID.landmarks, properties: ["type": "batched-model", "url": "mapbox://mapbox.mapbox-3dbuildings-v1"])
        let above = LayerPosition.above(MapScene.ID.buildings)
        try map.addLayer(with: Self.roofLayer, layerPosition: above)
        try map.addLayer(with: Self.landmarkLayer, layerPosition: above)
        try map.addLayer(with: Self.facadeLayer, layerPosition: above)
        try varyTrees()
    }

    private static var treeShape: [Any] {
        let number: [Any] = ["%", ["to-number", ["id"], 0], 11]
        let shape: [Any] = ["match", number, [6, 7], "tree-poplar", 8, "tree-pine", 9, "tree-blossom", "tree-leafy"]
        return ["match", ["coalesce", ["get", "leaf_type"], ""], "needleleaved", "tree-pine", shape]
    }

    /// Surtout des feuillus, quelques peupliers et sapins, de rares arbres en fleurs. Aucun n'a tout à fait la même taille.
    private func varyTrees() throws {
        let number: [Any] = ["%", ["to-number", ["id"], 0], 11], size: [Any] = ["random", 0.75, 1.2, ["id"]]
        for (property, value) in [
            "model-id": Self.treeShape,
            "model-rotation": [0, 0, ["*", 33, number]],
            "model-scale": [size, size, size]
        ] as [String: [Any]] {
            try map.setLayerProperty(for: MapScene.ID.trees, property: property, value: value)
        }
    }

    /// Suit le passage entre la carte à plat et la 3D.
    func draw(rise: Double, opacity: Double) throws {
        try map.setLayerProperty(for: ID.facades, property: "building-vertical-scale", value: rise)
        try map.setLayerProperty(for: ID.facades, property: "building-opacity", value: opacity)
        try map.setLayerProperty(for: ID.landmarks, property: "model-scale", value: [1, 1, rise])
        try map.setLayerProperty(for: ID.landmarks, property: "model-opacity", value: opacity)
        // Les objets des toits n'arrivent qu'une fois les immeubles sortis du sol.
        try map.setLayerProperty(for: ID.roofs, property: "model-opacity", value: min(max((rise - 0.85) / 0.15, 0), 1) * opacity)
    }

    // MARK: Carrés de ville

    private func open(_ tile: CityTile) {
        // La carte peut redemander un carré qu'elle a oublié : on lui redonne son contenu.
        let known = tiles[tile] ?? [:]
        tiles[tile] = known
        if known.isEmpty {
            hasNewTile = true
            updateSoon()
        }
        // Une réponse tout de suite, même vide : sans elle, la carte attendrait ce carré pour se dire prête.
        send(known, to: tile)
    }

    /// Libère la mémoire des quartiers laissés loin derrière.
    private func forgetFarTiles(from place: PlanePoint) {
        tiles = tiles.filter { (plane.point($0.key.center) - place).length < 3000 }
        known = known.filter { ($0.value.center - place).length < 3000 }
    }

    private func send(_ buildings: [Double: CityBuilding], to tile: CityTile) {
        let features = Self.features(buildings.values, in: tile, plane: plane)
        try? map.setCustomGeometrySourceTileData(forSourceId: ID.city, tileId: tile.canonical, features: features)
    }

    /// À appeler quand la carte a fini de recevoir un morceau de rue ou de ville.
    func dataDidLoad() {
        hasNewData = true
        updateSoon()
    }

    private func updateSoon() {
        guard !isWaiting else { return }
        isWaiting = true
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            self?.isWaiting = false
            self?.update()
        }
    }

    /// Chaque lecture de la carte ralentit une image : on ne relit que s'il y a du nouveau.
    private func update() {
        guard hasNewData || hasNewTile else { return }
        guard !isBusy, !tiles.isEmpty, Date().timeIntervalSince(lastQuery) > Self.pause else { return updateSoon() }
        isBusy = true
        let mustRead = hasNewData
        (hasNewData, hasNewTile) = (false, false)
        forgetFarTiles(from: plane.point(map.cameraState.center))
        let plane = plane, tiles = tiles, known = known
        Task { [weak self] in
            var found: [QueriedSourceFeature] = []
            if mustRead {
                for part in 0..<Self.parts {
                    await found += self?.readBuildings(part: part) ?? []
                    try? await Task.sleep(for: .milliseconds(25))
                }
            }
            // Hors du fil d'affichage, pour ne pas faire saccader la conduite.
            let (buildings, changes) = await Task.detached(priority: .utility) { [found] in
                // Un immeuble à cheval sur deux morceaux de carte s'agrandit quand le second arrive.
                let buildings = known.merging(CityBuilding.read(found.map(\.queriedFeature.feature), plane: plane)) {
                    $1.area > $0.area * 1.02 ? $1 : $0
                }
                let changed = CityTile.fill(tiles, with: buildings, plane: plane)
                return (buildings, changed.map { ($0.key, $0.value, Self.features($0.value.values, in: $0.key, plane: plane)) })
            }.value
            self?.known = buildings
            await self?.show(changes)
        }
    }

    /// Lire toute la ville d'un coup fige l'image un dixième de seconde : on la lit en plusieurs fois.
    private static let parts = 13
    /// Repos entre deux lectures, en secondes.
    private static let pause = 2.0

    private func readBuildings(part: Int) async -> [QueriedSourceFeature] {
        let options = SourceQueryOptions(sourceLayerIds: ["building"], filter: [
            "all", ["==", ["get", "extrude"], "true"], ["==", ["get", "underground"], "false"],
            ["==", ["%", ["to-number", ["id"], 0], Self.parts], part]
        ] as [Any])
        return await withCheckedContinuation { done in
            map.querySourceFeatures(for: "streets", options: options) { done.resume(returning: (try? $0.get()) ?? []) }
        }
    }

    private func show(_ changes: [(CityTile, [Double: CityBuilding], [Feature])]) async {
        for (tile, buildings, features) in changes where tiles[tile] != nil {
            tiles[tile] = buildings
            try? map.setCustomGeometrySourceTileData(forSourceId: ID.city, tileId: tile.canonical, features: features)
            // Un carré à la fois : la carte garde le temps d'afficher les images suivantes.
            try? await Task.sleep(for: .milliseconds(60))
        }
        if !changes.isEmpty { showRoofs() }
        // Le volume simple ne s'efface qu'une fois la façade en place : rien ne clignote.
        if !changes.isEmpty { try? await Task.sleep(for: .milliseconds(500)) }
        refreshHidden()
        lastQuery = Date()
        isBusy = false
    }

    /// Bâtiments traduits pour la carte. Chaque mur percé coûte du temps d'envoi : on ne garde que ceux qui se voient.
    private nonisolated static func features(_ buildings: some Collection<CityBuilding>, in tile: CityTile, plane: LocalPlane) -> [Feature] {
        // Au loin, seuls les grands murs ont des fenêtres.
        let shortest = tile.z > minimumZoom ? 2.5 : 9
        let shared = CityBuilding.sharedWalls(buildings)
        var all: [Feature] = []
        for building in buildings {
            let common: JSONObject = ["source_id": .number(building.id), "height": .number(building.height), "min_height": .number(building.base)]
            let look: JSONObject = ["facade": .boolean(building.height - building.base > 3.5),
                                    "roof": .string(building.roof), "design": .string(building.design.rawValue),
                                    "floors": .number(building.floors),
                                    "tint": .number(Double(building.pick(MapTheme.buildings.count, salt: 0)))]
            for piece in building.pieces {
                let ring = piece.outline.map(plane.coordinate)
                var body = Feature(geometry: .polygon(Polygon([ring + [ring[0]]])))
                body.identifier = .number(building.id)
                body.properties = common.merging(look) { a, _ in a }
                all.append(body)
                // Mapbox ne perce des fenêtres que dans les murs décrits ainsi, un par un.
                for wall in piece.walls where (wall.1 - wall.0).length > shortest && !shared.contains(.init(wall)) {
                    var line = Feature(geometry: .lineString(LineString([plane.coordinate(wall.0), plane.coordinate(wall.1)])))
                    line.identifier = .number(building.id)
                    // Sans ces trois informations, le mur reste nu.
                    line.properties = ["source_id": .number(building.id), "cross_perc": 0, "distance_to_road": 5]
                    all.append(line)
                }
            }
        }
        return all
    }

    private func showRoofs() {
        let buildings = tiles.values.reduce(into: [Double: CityBuilding]()) { $0.merge($1) { a, _ in a } }
        let waterTanks = plane.origin.longitude < -70 && plane.origin.longitude > -80
        let features = buildings.values.compactMap { building -> Feature? in
            guard let item = building.roofItem(waterTanks: waterTanks) else { return nil }
            var feature = Feature(geometry: .point(Point(plane.coordinate(item.point))))
            feature.properties = ["model": .string(item.model), "height": .number(item.height), "bearing": .number(item.bearing)]
            return feature
        }
        map.updateGeoJSONSource(withId: ID.roofs, geoJSON: .featureCollection(FeatureCollection(features: features)))
    }

    /// Efface les volumes simples remplacés, et remet ceux dont le carré est parti.
    private func refreshHidden() {
        // La carte affiche l'un ou l'autre niveau de détail : la façade doit être prête dans tous ceux qui sont ouverts.
        var now: Set<Double> = []
        let zooms = Set(tiles.keys.map(\.z))
        for (id, building) in tiles.values.joined() where !now.contains(id) {
            let center = plane.coordinate(building.center)
            if zooms.allSatisfy({ tiles[CityTile(z: $0, containing: center)]?.keys.contains(id) != false }) { now.insert(id) }
        }
        for id in hidden.symmetricDifference(now) {
            map.setFeatureState(sourceId: "streets", sourceLayerId: "building", featureId: String(Int(id)),
                                state: ["hidden": now.contains(id)]) { _ in }
        }
        hidden = now
    }

    // MARK: Couches

    private static let colors = zip(MapTheme.buildings, MapTheme.roofs).map { (StyleColor($0).rawValue, StyleColor($1).rawValue) }

    private static var facadeColor: [Any] {
        ["match", ["get", "building-part"],
         "window", StyleColor(MapTheme.window).rawValue,
         "door", StyleColor(MapTheme.door).rawValue,
         "roof", byTint(colors.map(\.1)),
         byTint(colors.map(\.0))]
    }

    private static var landmarkColor: [Any] {
        ["match", ["get", "part"],
         "roof", StyleColor(MapTheme.landmarkRoof).rawValue,
         "window", StyleColor(MapTheme.window).rawValue,
         "door", StyleColor(MapTheme.door).rawValue,
         StyleColor(MapTheme.landmark).rawValue]
    }

    private static func byTint(_ values: [String]) -> [Any] {
        ["match", ["get", "tint"]] + values.dropLast().enumerated().flatMap { [$0.offset, $0.element] as [Any] } + [values.last!]
    }

    private static func byDesign(_ value: (CityBuilding.Design) -> Any) -> [Any] {
        ["match", ["get", "design"]] + CityBuilding.Design.allCases.dropLast().flatMap { [$0.rawValue, value($0)] as [Any] }
            + [value(CityBuilding.Design.allCases.last!)]
    }

    private static var facadeLayer: [String: Any] {
        ["id": ID.facades, "type": "building", "source": ID.city, "minzoom": minimumZoom, "slot": "middle",
         "layout": [
            "building-facade": ["get", "facade"],
            "building-roof-shape": ["get", "roof"],
            "building-height": ["get", "height"],
            "building-base": ["get", "min_height"],
            "building-facade-floors": ["get", "floors"],
            "building-facade-unit-width": byDesign {
                switch $0 { case .house: 4.2; case .old: 3.2; case .homes: 4.6; case .office: 6.0; case .tower: 5.0; case .hall: 9.0; case .civic: 5.0 }
            },
            "building-facade-window": byDesign { design -> Any in
                let size: [Double] = switch design {
                case .house: [0.36, 0.44]
                case .old: [0.42, 0.66]
                case .homes: [0.62, 0.48]
                case .office: [0.9, 0.56]
                case .tower: [0.8, 0.8]
                case .hall: [0.7, 0.34]
                case .civic: [0.4, 0.76]
                }
                return ["literal", size]
            }
         ] as [String: Any],
         "paint": [
            "building-color": facadeColor,
            "building-facade-emissive-chance": 0.06,
            "building-ambient-occlusion-intensity": 0.4
         ] as [String: Any]]
    }

    private static var roofLayer: [String: Any] {
        ["id": ID.roofs, "type": "model", "source": ID.roofs, "minzoom": minimumZoom, "slot": "middle",
         "layout": ["model-id": ["get", "model"]],
         "paint": ["model-scale": [1.25, 1.25, 1.25],
                   "model-translation": [0, 0, ["get", "height"]] as [Any],
                   "model-rotation": [0, 0, ["get", "bearing"]] as [Any],
                   "model-emissive-strength": 0.15,
                   "model-cast-shadows": true] as [String: Any]]
    }

    /// Monuments connus, modélisés par Mapbox, dans nos couleurs et sans leurs reflets.
    private static var landmarkLayer: [String: Any] {
        ["id": ID.landmarks, "type": "model", "source": ID.landmarks, "minzoom": 14, "slot": "middle",
         "paint": ["model-color": landmarkColor,
                   "model-color-mix-intensity": 1,
                   "model-emissive-strength": 0.05,
                   "model-ambient-occlusion-intensity": 0.6,
                   "model-roughness": 1] as [String: Any]]
    }
}

/// Carré de la carte. Un bâtiment appartient au carré où se trouve son centre, et n'est donc jamais coupé.
struct CityTile: Hashable {
    var z: Int, x: Int, y: Int

    init(_ id: CanonicalTileID) { (z, x, y) = (Int(id.z), Int(id.x), Int(id.y)) }

    init(z: Int, containing c: CLLocationCoordinate2D) {
        let n = pow(2, Double(z)), latitude = c.latitude * .pi / 180
        self.z = z
        x = Int((c.longitude + 180) / 360 * n)
        y = Int((1 - asinh(tan(latitude)) / .pi) / 2 * n)
    }

    var center: CLLocationCoordinate2D {
        let n = pow(2, Double(z))
        return .init(latitude: atan(sinh(.pi * (1 - 2 * (Double(y) + 0.5) / n))) * 180 / .pi, longitude: (Double(x) + 0.5) / n * 360 - 180)
    }

    var canonical: CanonicalTileID { CanonicalTileID(z: UInt8(z), x: UInt32(x), y: UInt32(y)) }

    /// Range les immeubles dans leurs carrés. Ne renvoie que les carrés qui ont gagné quelque chose.
    static func fill(_ tiles: [CityTile: [Double: CityBuilding]], with buildings: [Double: CityBuilding],
                     plane: LocalPlane) -> [CityTile: [Double: CityBuilding]] {
        let zooms = Set(tiles.keys.map(\.z))
        var changed: [CityTile: [Double: CityBuilding]] = [:], completed: Set<CityTile> = []
        for (id, building) in buildings {
            let center = plane.coordinate(building.center)
            for z in zooms {
                let tile = CityTile(z: z, containing: center)
                guard let known = tiles[tile] else { continue }
                // Un bâtiment à cheval sur deux tuiles s'agrandit quand la seconde arrive.
                if let old = known[id] {
                    if building.area < old.area * 1.02 { continue }
                    completed.insert(tile)
                }
                changed[tile, default: known][id] = building
            }
        }
        // Pour un ou deux bâtiments de plus, on ne renvoie pas tout le carré : ils gardent leur volume simple.
        return changed.filter { tile, buildings in
            completed.contains(tile) || Double(buildings.count) > Double(tiles[tile]?.count ?? 0) * 1.05
        }
    }
}

extension CityBuilding {
    /// Immeubles donnés par la carte, dont les morceaux sont réunis.
    static func read(_ features: [Feature], plane: LocalPlane) -> [Double: CityBuilding] {
        var groups: [Double: (properties: JSONObject, polygons: [[[PlanePoint]]])] = [:]
        for feature in features {
            guard case .number(let id)? = feature.identifier, let properties = feature.properties else { continue }
            let polygons: [Polygon]
            switch feature.geometry {
            case .polygon(let polygon): polygons = [polygon]
            case .multiPolygon(let group): polygons = group.polygons
            default: continue
            }
            for polygon in polygons {
                let rings = polygon.coordinates.map { Array($0.dropLast().map(plane.point)) }.filter { $0.count > 2 }
                groups[id, default: (properties, [])].polygons.append(rings)
            }
        }
        return groups.reduce(into: [:]) { all, item in
            let (id, group) = item
            func number(_ key: String) -> Double { if case .number(let n)?? = group.properties[key] { n } else { 0 } }
            var type = ""
            if case .string(let name)?? = group.properties["type"] { type = name }
            all[id] = CityBuilding(id: id, height: number("height"), base: number("min_height"), type: type, polygons: group.polygons)
        }
    }
}
