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
    /// De petits carrés, d'environ 400 m : en envoyer un fige l'image bien moins longtemps qu'un grand.
    private static let tileZoom = 16
    private static let roofModels = ["roof-unit", "roof-tank"]

    private let map: MapboxMap
    private let plane: LocalPlane
    /// Carrés demandés par la carte, avec les bâtiments déjà envoyés.
    private var tiles: [CityTile: [Double: CityBuilding]] = [:]
    /// Tous les immeubles déjà lus, pour remplir un nouveau carré sans relire la carte.
    private var known: [Double: CityBuilding] = [:]
    /// Les mêmes, découpés en niveaux : ce que l'on dessine.
    private var shown: [Double: CityBuilding] = [:]
    /// Change à chaque nouveau découpage : un carré rempli avec l'ancien est aussitôt repris.
    private var revision = 0
    /// Hauteurs déjà données aux volumes simples.
    private var simpleHeights: [Double: CityBuilding.SimpleHeight] = [:]
    /// Immeubles lus en entier, et si c'était de près : inutile de les redemander.
    private var settled: [Double: Bool] = [:]
    private var lastQuery = Date.distantPast
    /// La carte a reçu de nouvelles données, ou demandé un nouveau carré.
    private var hasNewData = true
    private var hasNewTile = false
    /// Quelques bâtiments attendent peut-être encore leur façade : on les envoie une fois la carte calme.
    private var isUnfinished = false
    /// Une première lecture est finie ; des rues sont arrivées depuis la dernière.
    private var hasRead = false, hasUnreadStreets = true
    /// Tant que la ville n'est pas à l'écran, rien ne sert de ménager les images : on lit et on envoie sans pause.
    var isHurried = true { didSet { if oldValue, !isHurried, !isRestored { (startsOver, hasNewData) = (true, true); updateSoon() } } }
    /// Pendant l'ouverture, la carte donne d'abord des contours simplifiés : chaque lecture repart de zéro, et une dernière suit.
    private var startsOver = true
    private var isRestored = false
    /// Tout le quartier a ses façades.
    private(set) var isDrawn = false
    /// Dernière ville lue. Changer de style recharge toute la carte : sans elle, les immeubles perdraient leurs fenêtres plusieurs secondes.
    private static var remembered: (origin: CLLocationCoordinate2D, known: [Double: CityBuilding], shown: [Double: CityBuilding], heights: [Double: CityBuilding.SimpleHeight], settled: [Double: Bool], attempts: [Double: Int])?
    /// Envois de façades interrompus pour lire la suite de la ville.
    private var earlyStops = 0
    private var isBusy = false
    private var isWaiting = false
    /// Carrés dont la réponse se prépare : la carte les demande souvent deux fois de suite.
    private var opening: Set<CityTile> = []
    /// Tous les carrés demandés par la carte : elle les garde en mémoire et ne les redemande pas.
    private var asked: Set<CityTile> = []
    private var lastLook = Date.distantPast
    /// Contour à essayer pour les immeubles que la carte a refusés (voir `CityBuilding.outlines`).
    private var attempts: [Double: Int] = [:]
    private var isChecking = false
    private var lastCheck = Date.distantPast
    private var landmarksHaveWindows = true

    init(map: MapboxMap, plane: LocalPlane) throws {
        self.map = map
        self.plane = plane
        for name in Self.roofModels {
            if let url = ModelPaint.url(name, .current) {
                try map.addStyleModel(modelId: name, modelUri: url.absoluteString)
            }
        }
        let zoom = UInt8(Self.tileZoom)
        var source = CustomGeometrySource(id: ID.city, options: CustomGeometrySourceOptions(
            fetchTileFunction: { [weak self] id in Task { @MainActor in self?.open(CityTile(id)) } },
            // La carte annule aussi des carrés qu'elle affiche encore : `forgetFarTiles` s'en charge à sa place.
            cancelTileFunction: { _ in },
            minZoom: zoom, maxZoom: zoom, // Un seul niveau de détail : rien ne disparaît en zoomant.
            tileOptions: TileOptions(tolerance: 0, tileSize: 256, buffer: 128, clip: false, wrap: false)))
        // Les quartiers sortis de l'écran restent prêts : en y revenant, leurs façades sont déjà là.
        source.tileCacheBudget = .tiles(480)
        try map.addSource(source)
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
        restore()
    }

    private func restore() {
        guard let old = Self.remembered, old.origin.latitude == plane.origin.latitude, old.origin.longitude == plane.origin.longitude else { return }
        (isRestored, startsOver) = (true, false)
        (known, shown, settled, attempts) = (old.known, old.shown, old.settled, old.attempts)
        setHeights(old.heights)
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
            "model-scale": GroundScene.treeScale(size)
        ] as [String: [Any]] {
            try map.setLayerProperty(for: MapScene.ID.trees, property: property, value: value)
        }
    }

    /// Suit le passage entre la carte à plat et la 3D. Sans façades, les volumes simples posés derrière suffisent.
    func draw(rise: Double, opacity: Double, hasFacades: Bool) throws {
        try map.setLayerProperty(for: ID.facades, property: "building-vertical-scale", value: rise)
        try map.setLayerProperty(for: ID.facades, property: "building-opacity", value: hasFacades ? opacity : 0)
        try map.setLayerProperty(for: ID.landmarks, property: "model-scale", value: [1, 1, rise])
        try map.setLayerProperty(for: ID.landmarks, property: "model-opacity", value: opacity)
        if hasFacades != landmarksHaveWindows {
            landmarksHaveWindows = hasFacades
            try map.setLayerProperty(for: ID.landmarks, property: "model-color", value: Self.landmarkColor(hasWindows: hasFacades))
        }
        // Les objets des toits n'arrivent qu'une fois les immeubles sortis du sol.
        try map.setLayerProperty(for: ID.roofs, property: "model-opacity", value: hasFacades ? min(max((rise - 0.85) / 0.15, 0), 1) * opacity : 0)
    }

    #if DEBUG
    /// Morceau de la carte dont le bâtiment, mesuré par la Région, prend la place.
    func isReplaced(_ id: Double) -> Bool { known[id]?.type == "building:part" && shown[id] == nil }

    /// Immeubles dont un carré affiché ne montre pas toute la forme connue.
    var cutBuildings: Set<Double> {
        var cut: Set<Double> = []
        for (tile, buildings) in tiles {
            for (id, building) in buildings {
                guard let whole = shown[id] else { continue }
                if building.area < whole.area * 0.98 { cut.insert(id) }
                let isMissingNextDoor = CityTile.touched(by: whole, z: tile.z, plane: plane).contains { next in
                    tiles[next].map { !$0.isEmpty && $0[id] == nil } ?? false
                }
                if isMissingNextDoor { cut.insert(id) }
            }
        }
        return cut
    }
    #endif

    /// Tous les bâtiments que la carte a donnés sont lus. Leurs façades, envoyées une à une, peuvent prendre encore vingt secondes :
    /// les jardins n'ont pas à les attendre.
    var isSettled: Bool { hasRead && !hasUnreadStreets }

    /// Bâtiments lus jusqu'ici.
    var buildings: [CityBuilding] { Array(known.values) }

    /// Les mêmes, avec leurs niveaux et leur allure.
    var drawn: [CityBuilding] { Array(shown.values) }
    /// Appelé quand de nouveaux bâtiments sont connus.
    var onBuildings: (() -> Void)?

    // MARK: Carrés de ville

    private func open(_ tile: CityTile) {
        guard opening.insert(tile).inserted else { return }
        asked.insert(tile)
        if tiles[tile] == nil { tiles[tile] = [:] }
        if tiles[tile]?.isEmpty == true {
            hasNewTile = true
            hasNewData = true // Les rues de ce quartier sont peut-être déjà là : rien d'autre ne lancerait la lecture.
            updateSoon()
        }
        // On répond avec tout ce qu'on connaît déjà du quartier. Même vide, la réponse est nécessaire :
        // sans elle, la carte attendrait ce carré pour se dire prête.
        let revision = revision, current = tiles[tile] ?? [:], known = shown, plane = plane, attempts = attempts
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(30))
            let (buildings, features) = await Task.detached(priority: .userInitiated) {
                let mine = CityTile.fill([tile: current], with: known, plane: plane)[tile] ?? current
                return (mine, Self.features(mine.values, in: tile, plane: plane, attempts: attempts))
            }.value
            // Une lecture plus complète a pu arriver entre-temps.
            self?.opening.remove(tile)
            defer { if let self, self.revision != revision { self.open(tile) } }
            guard let self, let now = self.tiles[tile], now.count <= buildings.count else { return }
            self.tiles[tile] = buildings
            try? map.setCustomGeometrySourceTileData(forSourceId: ID.city, tileId: tile.canonical, features: features)
        }
    }

    /// De retour dans un quartier oublié, on rouvre ses carrés : sans cela, ses immeubles resteraient sans façade.
    func lookAround() {
        guard Date().timeIntervalSince(lastLook) > 0.5 else { return }
        lastLook = Date()
        let place = plane.point(map.cameraState.center)
        for tile in asked where tiles[tile] == nil && (plane.point(tile.center) - place).length < 2500 { open(tile) }
    }

    /// Libère la mémoire des quartiers laissés loin derrière.
    private func forgetFarTiles(from place: PlanePoint) {
        tiles = tiles.filter { (plane.point($0.key.center) - place).length < 3000 }
        known = known.filter { ($0.value.center - place).length < 3000 }
        settled = settled.filter { known[$0.key] != nil }
    }

    /// À appeler quand la carte a fini de recevoir un morceau de rue ou de ville.
    func dataDidLoad() {
        hasNewData = true
        hasUnreadStreets = true
        updateSoon()
    }

    private func updateSoon() {
        guard !isWaiting else { return }
        isWaiting = true
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(self?.isHurried == true ? 0.25 : 1))
            self?.isWaiting = false
            self?.update()
        }
    }

    /// Chaque lecture de la carte ralentit une image : on ne relit que s'il y a du nouveau.
    private func update() {
        guard hasNewData || hasNewTile || isUnfinished else { return }
        guard !isBusy, !tiles.isEmpty, Date().timeIntervalSince(lastQuery) > (isHurried ? 0.2 : Self.pause) else { return updateSoon() }
        isBusy = true
        let mustRead = hasNewData, isLast = !hasNewData && !hasNewTile
        isUnfinished = !isLast
        (hasNewData, hasNewTile) = (false, false)
        if mustRead { (hasRead, hasUnreadStreets) = (false, false) }
        let place = plane.point(map.cameraState.center)
        forgetFarTiles(from: place)
        let isFresh = startsOver && mustRead
        if !isHurried { startsOver = false }
        let plane = plane, tiles = tiles, known = isFresh ? [:] : known, shown = shown, settled = isFresh ? [:] : settled, attempts = attempts
        // La première lecture rapporte tout le quartier, les suivantes seulement ce qui est nouveau.
        // Un immeuble vu de loin a un contour simplifié : on le relit une fois en s'approchant.
        let parts = settled.isEmpty ? 13 : 4
        let skipped = settled.filter { id, isPrecise in
            isPrecise || known[id].map { ($0.center - place).length > 900 } ?? false
        }.map { Int($0.key) }
        Task { [weak self] in
            var found: [QueriedSourceFeature] = [], shops: [QueriedSourceFeature] = []
            if mustRead {
                for part in 0..<parts {
                    await found += self?.readBuildings(part: part, of: parts, except: skipped) ?? []
                    try? await Task.sleep(for: .milliseconds(self?.isHurried == true ? 4 : 25))
                }
                shops = await self?.readShops() ?? []
            }
            // Hors du fil d'affichage, pour ne pas faire saccader la conduite.
            let (buildings, volumes, heights, complete, changes) = await Task.detached(priority: .userInitiated) { [found, shops] in
                // Un immeuble à cheval sur deux morceaux de carte s'agrandit quand le second arrive.
                let read = CityBuilding.read(found.map(\.queriedFeature.feature), plane: plane)
                let places = shops.compactMap { shop -> PlanePoint? in
                    if case .point(let point)? = shop.queriedFeature.feature.geometry { plane.point(point.coordinates) } else { nil }
                }
                let all = known.merging(read) { $0.merging($1) }
                let fresh = Set(read.keys.filter { id in all[id].map { !$0.isMeasured || $0.corners != known[id]?.corners } ?? false })
                let buildings = Neighbourhood.styled(MeasuredLevels.shared.measured(all, plane: plane), shops: places)
                let volumes = CityBuilding.drawn(buildings, fresh: fresh, after: shown)
                let heights = CityBuilding.simpleHeights(buildings, drawn: volumes)
                // Au bord d'un morceau de carte, un immeuble peut être coupé : ceux-là restent à relire.
                var seen = settled
                for id in read.keys {
                    guard let building = buildings[id], CityTile.holds(building, z: 16, plane: plane) else { continue }
                    seen[id] = (building.center - place).length < 900
                }
                let changed = CityTile.fill(tiles, with: volumes, plane: plane, all: isLast)
                return (buildings, volumes, heights, seen, changed.map { ($0.key, $0.value, Self.features($0.value.values, in: $0.key, plane: plane, attempts: attempts)) })
            }.value
            self?.known = buildings
            let hasMore = volumes.count != self?.shown.count
            self?.replace(volumes, since: tiles)
            self?.hasRead = true
            if hasMore { self?.onBuildings?() }
            self?.setHeights(heights)
            self?.settled = complete
            if let self, !self.startsOver { Self.remembered = (plane.origin, buildings, volumes, heights, complete, self.attempts) }
            await self?.show(changes)
        }
    }

    /// Les carrés ouverts pendant le calcul ont reçu l'ancien découpage : on les remplit de nouveau.
    private func replace(_ volumes: [Double: CityBuilding], since read: [CityTile: [Double: CityBuilding]]) {
        shown = volumes
        revision += 1
        for tile in tiles.keys where read[tile] == nil { open(tile) }
    }

    /// Repos entre deux lectures, en secondes.
    private static let pause = 4.0

    /// Lire toute la ville d'un coup fige l'image un dixième de seconde : on la lit en plusieurs fois.
    private func readBuildings(part: Int, of parts: Int, except skipped: [Int]) async -> [QueriedSourceFeature] {
        let isNew: Any = skipped.isEmpty ? true : ["match", ["to-number", ["id"], 0], skipped, false, true] as [Any]
        let options = SourceQueryOptions(sourceLayerIds: ["building"], filter: [
            "all", ["==", ["get", "extrude"], "true"], ["==", ["get", "underground"], "false"],
            ["==", ["%", ["to-number", ["id"], 0], parts], part], isNew
        ] as [Any])
        return await withCheckedContinuation { done in
            map.querySourceFeatures(for: "streets", options: options) { done.resume(returning: (try? $0.get()) ?? []) }
        }
    }

    /// Magasins, cafés et restaurants : seuls leurs immeubles ont un rez-de-chaussée vitré.
    private func readShops() async -> [QueriedSourceFeature] {
        let kinds = ["store_like", "food_and_drink", "food_and_drink_stores"]
        let options = SourceQueryOptions(sourceLayerIds: ["poi_label"], filter: ["match", ["get", "class"], kinds, true, false] as [Any])
        return await withCheckedContinuation { done in
            map.querySourceFeatures(for: "streets", options: options) { done.resume(returning: (try? $0.get()) ?? []) }
        }
    }

    /// Peu à la fois, pour ne pas figer l'image.
    private func setHeights(_ heights: [Double: CityBuilding.SimpleHeight]) {
        Task { [weak self] in
            for (i, (id, height)) in heights.enumerated() {
                guard let self else { return }
                if simpleHeights[id].map({ abs($0.main - height.main) > 0.5 || abs($0.low - height.low) > 0.5 }) ?? true {
                    simpleHeights[id] = height
                    map.setFeatureState(sourceId: "streets", sourceLayerId: "building", featureId: String(Int(id)),
                                        state: ["main": height.main, "low": height.low]) { _ in }
                }
                if i % 300 == 299 { try? await Task.sleep(for: .milliseconds(16)) }
            }
        }
    }

    private func show(_ changes: [(CityTile, [Double: CityBuilding], [Feature])]) async {
        for (tile, buildings, features) in changes where tiles[tile] != nil {
            // Au démarrage, les rues arrivent par vagues : on lit d'abord toute la ville. Les carrés laissés de côté partent à la lecture suivante.
            if hasUnreadStreets, earlyStops < 3 {
                earlyStops += 1
                lastQuery = .distantPast
                isBusy = false
                isUnfinished = true
                return updateSoon()
            }
            tiles[tile] = buildings
            try? map.setCustomGeometrySourceTileData(forSourceId: ID.city, tileId: tile.canonical, features: features)
            // Un carré à la fois : la carte garde le temps d'afficher les images suivantes.
            try? await Task.sleep(for: .milliseconds(isHurried ? 12 : 60))
        }
        if !changes.isEmpty || !isDrawn { showRoofs() }
        if !hasUnreadStreets, !hasNewTile, !isUnfinished { isDrawn = true }
        lastQuery = Date()
        isBusy = false
        if isUnfinished { updateSoon() }
    }

    /// Bâtiments traduits pour la carte. Chaque mur percé coûte du temps d'envoi : on ne garde que ceux qui se voient.
    private nonisolated static func features(_ buildings: some Collection<CityBuilding>, in tile: CityTile, plane: LocalPlane, attempts: [Double: Int]) -> [Feature] {
        let shortest = 4.0, box = tile.box(in: plane)
        let shared = CityBuilding.sharedWalls(buildings), neighbours = CityBuilding.wallHeights(buildings)
        var all: [Feature] = []
        let hidden = CityBuilding.hidden(buildings)
        let roofs = SharedRoof.over(buildings).filter { box.contains(.init(around: $0.outline).widened(by: 1)) }
        let eaves = roofs.reduce(into: [Double: Double]()) { all, roof in for (i, id) in roof.members.sorted().enumerated() { all[id] = roof.eaves - Double(i) * 0.06 } } // jamais deux dessus au même niveau
        func block(_ ring: [PlanePoint], id: Double, from base: Double, to height: Double, roof: String, tint: Int) {
            let ring = ring.map(plane.coordinate)
            var block = Feature(geometry: .polygon(Polygon([ring + [ring[0]]])))
            block.properties = ["source_id": .number(id), "height": .number(height), "min_height": .number(base), "facade": false,
                                "roof": .string(roof), "design": "row", "floors": 1, "tint": .number(Double(tint)), "roof_tint": .number(Double(tint))]
            all.append(block)
        }
        for roof in roofs {
            let id = -(roof.members.min() ?? 0)
            block(roof.outline, id: id - 0.1, from: 0, to: roof.height, roof: "gabled", tint: roof.tint)
            for (i, ring) in roof.chimneys.enumerated() {
                block(ring, id: id - 0.2 - Double(i) / 100, from: roof.eaves, to: roof.height + 1, roof: "flat", tint: (roof.tint + 2) % 4)
            }
        }
        for building in buildings where !hidden.contains(building.id) {
            // La carte refuse les immeubles qui débordent de leur carré : chaque carré en dessine sa part.
            let skins = building.pieces.map { building.wrapped($0, neighbours: neighbours, attempt: attempts[building.id] ?? 0) }
            let isWhole = box.contains(.init(around: skins.flatMap(\.outline)))
            let common: JSONObject = ["source_id": .number(building.id), "height": .number(eaves[building.id] ?? building.facadeHeight), "min_height": .number(building.facadeBase)]
            let look: JSONObject = ["facade": .boolean(building.hasWindows),
                                    "roof": .string(isWhole && eaves[building.id] == nil ? building.roof : "flat"), "design": .string(building.design.rawValue),
                                    "floors": .number(building.floors),
                                    "tint": .number(Double(building.tint)), "roof_tint": .number(Double(building.tint))]
            if isWhole, eaves[building.id] == nil, let chimney = building.chimney {
                block(chimney, id: -building.id - 0.5, from: building.facadeHeight - 1, to: building.facadeHeight + 0.9, roof: "flat", tint: building.tint)
            }
            for skin in skins {
                let outline = isWhole ? skin.outline : Outline.clipped(skin.outline, to: box)
                guard outline.count > 2, Outline.area(outline) > 0.5 else { continue }
                let ring = outline.map(plane.coordinate)
                var body = Feature(geometry: .polygon(Polygon([ring + [ring[0]]])))
                body.identifier = .number(building.id)
                body.properties = common.merging(look) { a, _ in a }
                all.append(body)
                if building.facadeBase > building.base {
                    // Socle plein sous les fenêtres : sans lui, un vide noir court au pied des murs.
                    var foot = body
                    foot.identifier = nil // Sinon il hérite des murs percés de l'immeuble.
                    foot.properties = common.merging(look) { a, _ in a }.merging([
                        "source_id": .number(-building.id), "height": .number(building.facadeBase + 0.02), "min_height": .number(building.base),
                        "facade": false, "roof": "flat"]) { _, new in new }
                    all.append(foot)
                }
                // Mapbox ne perce des fenêtres que dans les murs décrits ainsi, un par un.
                for wall in skin.walls where building.hasWindows && !shared.contains(.init(wall.original)) {
                    guard let wall = isWhole ? wall.line : Outline.clipped(wall.line, to: box), (wall.1 - wall.0).length > shortest else { continue }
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

    // MARK: Immeubles refusés

    /// La carte est au repos : les immeubles restés lisses malgré leur façade sont redessinés avec un autre contour.
    func checkFacades() {
        guard !isChecking, !isBusy, !isUnfinished, !hasNewData, !hasNewTile, opening.isEmpty,
              Date().timeIntervalSince(lastCheck) > 2, map.cameraState.zoom > Double(Self.minimumZoom) else { return }
        isChecking = true
        Task { [weak self] in
            await self?.redrawRefused()
            self?.isChecking = false
            self?.lastCheck = Date()
        }
    }

    private func redrawRefused() async {
        let volumes = await visible(MapScene.ID.buildings), drawn = await visible(ID.facades)
        let parts = shown.keys.filter { CityBuilding.owner($0) != $0 && volumes.contains(CityBuilding.owner($0)) }
        let refused = volumes.union(parts).subtracting(drawn).filter { shown[$0] != nil && (self.attempts[$0] ?? 0) < CityBuilding.outlines.count - 1 }
        let places = tiles.filter { tile in refused.contains { tile.value[$0] != nil } }
        guard !places.isEmpty, !isBusy else { return }
        isBusy = true
        for id in refused { self.attempts[id, default: 0] += 1 }
        let plane = plane, attempts = attempts
        let changes = await Task.detached(priority: .utility) {
            places.map { ($0.key, $0.value, Self.features($0.value.values, in: $0.key, plane: plane, attempts: attempts)) }
        }.value
        await show(changes)
    }

    private func visible(_ layer: String) async -> Set<Double> {
        await withCheckedContinuation { done in
            map.queryRenderedFeatures(with: UIScreen.main.bounds, options: RenderedQueryOptions(layerIds: [layer], filter: nil)) { result in
                done.resume(returning: Set(((try? result.get()) ?? []).compactMap {
                    if case .number(let id)? = $0.queriedFeature.feature.identifier { id } else { nil }
                }))
            }
        }
    }

    private func showRoofs() {
        let buildings = tiles.values.reduce(into: [Double: CityBuilding]()) { $0.merge($1) { a, _ in a } }
        let waterTanks = plane.origin.longitude < -70 && plane.origin.longitude > -80
        let features = buildings.values.flatMap { building in
            building.roofItems(waterTanks: waterTanks).map { item in
                var feature = Feature(geometry: .point(Point(plane.coordinate(item.point))))
                feature.properties = ["model": .string(item.model), "height": .number(building.facadeHeight), "bearing": .number(item.bearing)]
                return feature
            }
        }
        map.updateGeoJSONSource(withId: ID.roofs, geoJSON: .featureCollection(FeatureCollection(features: features)))
    }

    // MARK: Couches

    private static var colors: [(String, String)] { zip(MapTheme.current.buildings, MapTheme.current.roofs).map { (StyleColor($0).rawValue, StyleColor($1).rawValue) } }

    private static var facadeColor: [Any] {
        ["match", ["get", "building-part"],
         "window", StyleColor(MapTheme.current.window).rawValue,
         "door", StyleColor(MapTheme.current.door).rawValue,
         "roof", byTint(colors.map(\.1), of: "roof_tint"),
         byTint(colors.map(\.0))]
    }

    private static func landmarkColor(hasWindows: Bool = true) -> [Any] {
        ["match", ["get", "part"],
         "roof", StyleColor(MapTheme.current.landmarkRoof).rawValue,
         "window", StyleColor(hasWindows ? MapTheme.current.window : MapTheme.current.landmark).rawValue,
         "door", StyleColor(hasWindows ? MapTheme.current.door : MapTheme.current.landmark).rawValue,
         StyleColor(MapTheme.current.landmark).rawValue]
    }

    private static func byTint(_ values: [String], of property: String = "tint") -> [Any] {
        ["match", ["get", property]] + values.dropLast().enumerated().flatMap { [$0.offset, $0.element] as [Any] } + [values.last!]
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
                switch $0 { case .house: 4.0; case .row, .shed: 3.0; case .townhouse: 2.8; case .old: 3.2; case .homes: 4.6; case .office: 6.0; case .tower: 5.0; case .hall: 9.0; case .civic: 5.0 }
            },
            "building-facade-window": byDesign { design -> Any in
                let size: [Double] = switch design {
                case .house: [0.36, 0.44]
                case .row, .shed: [0.42, 0.46]
                case .townhouse: [0.4, 0.6]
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
            "building-facade-emissive-chance": MapTheme.current.litWindows,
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
         "paint": ["model-color": landmarkColor(),
                   "model-color-mix-intensity": 1,
                   // Certaines tours ont des vitres « métalliques », noires sans reflets : de jour, elles s'éclairent un peu.
                   "model-emissive-strength": ["match", ["get", "part"], "window", MapTheme.current.landmarkGlass, 0.05] as [Any],
                   "model-ambient-occlusion-intensity": 0.6,
                   "model-roughness": 1] as [String: Any]]
    }
}

/// Carré de la carte. Un immeuble à cheval appartient à tous les carrés qu'il touche.
struct CityTile: Hashable {
    var z: Int, x: Int, y: Int

    init(_ id: CanonicalTileID) { (z, x, y) = (Int(id.z), Int(id.x), Int(id.y)) }

    init(z: Int, x: Int, y: Int) { (self.z, self.x, self.y) = (z, x, y) }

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

    func box(in plane: LocalPlane) -> Outline.Box {
        let n = pow(2, Double(z))
        func corner(_ x: Int, _ y: Int) -> PlanePoint {
            plane.point(.init(latitude: atan(sinh(.pi * (1 - 2 * Double(y) / n))) * 180 / .pi, longitude: Double(x) / n * 360 - 180))
        }
        return .init(low: corner(x, y + 1), high: corner(x + 1, y))
    }

    var canonical: CanonicalTileID { CanonicalTileID(z: UInt8(z), x: UInt32(x), y: UInt32(y)) }

    /// L'immeuble tient en entier dans un seul carré de ce niveau.
    static func holds(_ building: CityBuilding, z: Int, plane: LocalPlane) -> Bool {
        touched(by: building, z: z, plane: plane).count == 1
    }

    /// Carrés de ce niveau que touche l'immeuble.
    static func touched(by building: CityBuilding, z: Int, plane: LocalPlane) -> [CityTile] {
        let box = Outline.Box(around: building.pieces.flatMap(\.outline))
        let first = CityTile(z: z, containing: plane.coordinate(PlanePoint(x: box.low.x, y: box.high.y)))
        let last = CityTile(z: z, containing: plane.coordinate(PlanePoint(x: box.high.x, y: box.low.y)))
        return (first.x...last.x).flatMap { x in (first.y...last.y).map { CityTile(z: z, x: x, y: $0) } }
    }

    /// Range les immeubles dans leurs carrés. Ne renvoie que les carrés qui ont gagné quelque chose.
    static func fill(_ tiles: [CityTile: [Double: CityBuilding]], with buildings: [Double: CityBuilding],
                     plane: LocalPlane, all: Bool = false) -> [CityTile: [Double: CityBuilding]] {
        let zooms = Set(tiles.keys.map(\.z))
        var changed: [CityTile: [Double: CityBuilding]] = [:], completed: Set<CityTile> = []
        // Un bâtiment redécoupé ne laisse aucun de ses anciens niveaux, même dans un carré qu'il ne touche plus.
        for (tile, known) in tiles {
            for (id, old) in known {
                let owner = CityBuilding.owner(id), new = buildings[id]
                if let new {
                    guard old.whole != nil || new.whole != nil, !new.isSameVolume(as: old), !touched(by: new, z: tile.z, plane: plane).contains(tile) else { continue }
                } else if owner == id || buildings[owner] == nil { continue }
                changed[tile, default: known][id] = nil
                completed.insert(tile)
            }
        }
        for (id, building) in buildings {
            let places = zooms.flatMap { touched(by: building, z: $0, plane: plane) }
            for tile in places {
                guard let known = tiles[tile] else { continue }
                // Un immeuble se complète au fil des lectures.
                if let old = known[id] {
                    if building.whole == nil, old.whole == nil {
                        if building.area < old.area * 1.02 { continue }
                    } else if building.isSameVolume(as: old) { continue }
                    completed.insert(tile)
                } else if places.count > 1 {
                    // À cheval sur deux carrés, il lui faut ses deux moitiés de façade.
                    completed.insert(tile)
                }
                changed[tile, default: known][id] = building
            }
        }
        // Pour un ou deux bâtiments de plus, on ne renvoie pas tout le carré : ils gardent leur volume simple jusqu'à ce que la carte soit calme (`all`).
        return changed.filter { tile, buildings in
            all || completed.contains(tile) || Double(buildings.count) > Double(tiles[tile]?.count ?? 0) * 1.05
        }
    }
}

extension CityBuilding {
    func isSameVolume(as old: CityBuilding) -> Bool { abs(area - old.area) < old.area * 0.02 && height == old.height && (center - old.center).length < 1 }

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
