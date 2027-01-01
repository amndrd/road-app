@_spi(Experimental) import MapboxMaps // pour les modèles 3D du mobilier
import UIKit

/// Habille le sol : pavés autour des immeubles, places, allées et pelouses, puis buissons, bancs et fontaines dans les parcs.
@MainActor
final class GroundScene {
    private static let country = "countryside", yards = "courtyards"
    private static let furniture = "park-furniture", gardens = "garden-ground", trees = "garden-trees", hedgerows = "garden-hedges", screens = "garden-screens", pools = "garden-pools"
    private static let models = ["park-bush", "park-flowers", "park-bench", "park-fountain"]

    private let map: MapboxMap
    private let plane: LocalPlane
    private var lastPlace: PlanePoint?
    private var lastQuery = Date.distantPast
    private var hasNewData = true
    private var isBusy = false
    private var hidden = LonePaths()
    /// Voir `CityScene.isHurried`.
    var isHurried = true
    /// Le sol et les jardins sont à l'écran.
    private(set) var isDrawn = false
    /// Les jardins d'avant le changement de style sont déjà là : une lecture incomplète ne doit pas les remplacer.
    private var isRestored = false
    /// Dernier sol dessiné. Changer de style recharge toute la carte : sans lui, les jardins disparaîtraient plusieurs secondes.
    private static var remembered: (origin: CLLocationCoordinate2D, gardens: Gardens, country: Countryside, yards: Courtyards)?
    private var countryside = Countryside()
    private var courtyards = Courtyards()
    /// Bâtiments déjà déclarés avec ou sans jardin.
    private var hasGarden: [Double: Bool] = [:]
    /// Arbres que l'on peut rabaisser, et ceux qui le sont.
    private var standing: [Tree] = []
    private var lowered: Set<Tree.Key> = []
    private var drawnPresence = 1.0
    /// Sols déjà dessinés, gardés tant qu'ils restent en vue.
    private var soils: [Double: (outline: [PlanePoint], isLawn: Bool)] = [:]

    private struct Tree {
        struct Key: Hashable { var id: String; var isOurs: Bool }
        var key: Key, point: PlanePoint
    }

    init(map: MapboxMap, plane: LocalPlane) throws {
        self.map = map
        self.plane = plane
        for layer in Self.grounds { try map.addLayer(with: layer, layerPosition: .below("building-footprints")) }
        // L'herbe passe sous les pavés : là où une rue dense touche des villas, la ville l'emporte.
        // Tracée à partir de nos contours : dans les carrés de Mapbox, une bande si large serait coupée net au bord.
        var soil = GeoJSONSource(id: Self.gardens)
        soil.data = .featureCollection(FeatureCollection(features: []))
        soil.maxzoom = 14
        soil.buffer = 256
        try map.addSource(soil)
        for (id, isLawn) in [(Self.gardens, true), ("garden-paving", false)] {
            var layer = Self.line(id, "", ["==", ["get", "lawn"], isLawn], isLawn ? MapTheme.current.lawn : MapTheme.current.paving,
                                  width: isLawn ? 170 : 76, blur: isLawn ? 44 : 30)
            layer["source-layer"] = nil
            layer["source"] = Self.gardens
            try map.addLayer(with: layer, layerPosition: .below("ground-parking"))
        }
        // Tout en dessous : ce que la carte décrit l'emporte toujours.
        var meadow = GeoJSONSource(id: Self.country)
        meadow.data = .featureCollection(FeatureCollection(features: []))
        meadow.maxzoom = 14
        meadow.buffer = 256
        try map.addSource(meadow)
        var field = Self.fill(Self.country, "", [], MapTheme.current.grass, opacity: ["interpolate", ["linear"], ["zoom"], 14, 0, 15, 1] as [Any])
        var edge = Self.line("countryside-edge", "", [], MapTheme.current.grass, width: 34, blur: 20)
        for key in ["source-layer", "filter"] { (field[key], edge[key]) = (nil, nil) }
        (field["source"], edge["source"]) = (Self.country, Self.country)
        for layer in [field, edge] { try map.addLayer(with: layer, layerPosition: .below("ground-field")) }
        // Les cœurs d'îlots passent par-dessus les pavés que chaque immeuble pose autour de lui.
        var yard = GeoJSONSource(id: Self.yards)
        yard.data = .featureCollection(FeatureCollection(features: []))
        yard.maxzoom = 15
        try map.addSource(yard)
        var lawn = Self.fill(Self.yards, "", [], MapTheme.current.lawn, opacity: ["interpolate", ["linear"], ["zoom"], 14, 0, 15, 1] as [Any])
        var fringe = Self.line("courtyards-edge", "", [], MapTheme.current.lawn, width: 3, blur: 1.5)
        for key in ["source-layer", "filter"] { (lawn[key], fringe[key]) = (nil, nil) }
        (lawn["source"], fringe["source"]) = (Self.yards, Self.yards)
        for layer in [lawn, fringe] { try map.addLayer(with: layer, layerPosition: .below("ground-water")) }
        // Un aéroport se regarde de loin.
        for id in ["ground-apron", "ground-taxiway", "ground-runway"] {
            try map.setLayerProperty(for: id, property: "minzoom", value: 11)
            if id != "ground-apron" { try map.setLayerProperty(for: id, property: "line-opacity", value: 1) }
        }
        try map.addLayer(with: Self.hedges, layerPosition: .below(MapScene.ID.buildings))
        for name in Self.models {
            if let url = ModelPaint.url(name, .current) {
                try map.addStyleModel(modelId: name, modelUri: url.absoluteString)
            }
        }
        var source = GeoJSONSource(id: Self.furniture)
        source.data = .featureCollection(FeatureCollection(features: []))
        try map.addSource(source)
        try map.addLayer(with: [
            "id": Self.furniture, "type": "model", "source": Self.furniture, "minzoom": 15.5, "slot": "middle",
            "layout": ["model-id": ["get", "model"]],
            "paint": ["model-scale": [["get", "size"], ["get", "size"], ["get", "size"]],
                      "model-rotation": [0, 0, ["get", "bearing"]] as [Any],
                      "model-opacity": ["interpolate", ["linear"], ["zoom"], 15.5, 0, 16, 1] as [Any],
                      "model-cast-shadows": true] as [String: Any]
        ], layerPosition: .below(MapScene.ID.buildings))
        for id in [Self.trees, Self.hedgerows, Self.pools] {
            var source = GeoJSONSource(id: id)
            source.data = .featureCollection(FeatureCollection(features: []))
            try map.addSource(source)
        }
        try map.addLayer(with: [
            "id": Self.trees, "type": "model", "source": Self.trees, "minzoom": 15, "slot": "middle",
            "layout": ["model-id": ["get", "model"]],
            "paint": ["model-scale": Self.treeScale(["get", "size"]),
                      "model-rotation": [0, 0, ["get", "bearing"]] as [Any],
                      "model-opacity": ["interpolate", ["linear"], ["zoom"], 15, 0, 15.7, 1] as [Any],
                      "model-cast-shadows": true] as [String: Any]
        ], layerPosition: .below(MapScene.ID.buildings))
        for layer in Self.poolLayers.reversed() { try map.addLayer(with: layer, layerPosition: .above("ground-bridge")) }
        // Mapbox trace murets, clôtures et haies d'un trait, sans réglage : sur l'herbe, on dirait des bâtons oubliés. On repasse dessus.
        var screen = GeoJSONSource(id: Self.screens)
        screen.data = .featureCollection(FeatureCollection(features: []))
        try map.addSource(screen)
        try map.addLayer(with: [
            "id": Self.screens, "type": "line", "source": Self.screens, "minzoom": 16, "slot": "middle",
            "layout": ["line-cap": "round", "line-join": "round"],
            "paint": ["line-color": ["match", ["get", "ground"], "lawn", StyleColor(MapTheme.current.lawn).rawValue, "wood", StyleColor(MapTheme.current.wood).rawValue,
                                     "garden", StyleColor(MapTheme.current.garden).rawValue, "paving", StyleColor(MapTheme.current.paving).rawValue,
                                     StyleColor(MapTheme.current.grass).rawValue] as [Any],
                      "line-emissive-strength": 0.6, "line-width": ["interpolate", ["linear"], ["zoom"], 16, 3.5, 20, 9]] as [String: Any]
        ], layerPosition: .below(MapScene.ID.buildings))
        var hedgerow = Self.hedges
        for key in ["source-layer", "filter"] { hedgerow[key] = nil }
        (hedgerow["id"], hedgerow["source"]) = (Self.hedgerows, Self.hedgerows)
        var look = hedgerow["paint"] as? [String: Any] ?? [:]
        look["fill-extrusion-line-width"] = ["get", "width"]
        hedgerow["paint"] = look
        try map.addLayer(with: hedgerow, layerPosition: .below(MapScene.ID.buildings))
        restore()
    }

    /// Redessine tout de suite le sol d'avant le changement de style.
    private func restore() {
        guard let old = Self.remembered, old.origin.latitude == plane.origin.latitude, old.origin.longitude == plane.origin.longitude else { return }
        isRestored = true
        show(old.gardens)
        Task { [weak self] in
            let (country, yards) = await Task.detached(priority: .userInitiated) { (old.country.outlines(), old.yards.outlines()) }.value
            guard let self, countryside.grass.isEmpty, courtyards.grass.isEmpty else { return }
            (countryside, courtyards) = (old.country, old.yards)
            show(country, in: Self.country)
            show(yards, in: Self.yards)
            isDrawn = true
        }
    }

    /// Arbres, haies, buissons et bancs n'existent qu'en 3D : à plat, il ne reste que l'herbe. Ils sortent du sol avec les immeubles.
    /// Les couches restent actives : cachées, la carte oublierait leurs données, et les jardins ne sauraient plus où sont les arbres.
    /// `presence` : les jardins se montrent en fondu, avec les façades.
    func draw(rise: Double, presence: Double) throws {
        for (layer, far, near) in Self.plants {
            let shown = layer == Self.trees ? rise * presence : rise
            try map.setLayerProperty(for: layer, property: "model-opacity", value: ["interpolate", ["linear"], ["zoom"], far, 0, near, shown] as [Any])
        }
        if presence != drawnPresence {
            drawnPresence = presence
            for (layer, property) in [(Self.gardens, "line-opacity"), (Self.country, "fill-opacity"), ("countryside-edge", "line-opacity"),
                                      (Self.yards, "fill-opacity"), ("courtyards-edge", "line-opacity"), (Self.screens, "line-opacity")] {
                try map.setLayerProperty(for: layer, property: property, value: ["interpolate", ["linear"], ["zoom"], 14, 0, 15, presence] as [Any])
            }
        }
        for layer in ["park-hedges", Self.hedgerows] {
            try map.setLayerProperty(for: layer, property: "fill-extrusion-vertical-scale", value: rise)
            try map.setLayerProperty(for: layer, property: "fill-extrusion-opacity", value: layer == Self.hedgerows ? rise * presence : rise)
        }
    }

    /// Modèles plantés au sol, et les zooms entre lesquels ils apparaissent.
    private static let plants = [(MapScene.ID.trees, 15.0, 16.0), (trees, 15, 15.7), (furniture, 15.5, 16)]

    // MARK: Vue sur la voiture

    /// Un arbre rabaissé garde un quart de sa taille : un buisson. Mapbox ne sait pas rendre un seul arbre transparent.
    static func treeScale(_ size: [Any]) -> [Any] {
        let scale: [Any] = ["*", size, ["case", ["boolean", ["feature-state", "low"], false], 0.25, 1] as [Any]]
        return [scale, scale, scale]
    }

    /// Rabaisse les arbres plantés entre la caméra et la voiture. `size` : agrandissement de la voiture à l'écran.
    func clearView(of car: PlanePoint, bearing: Double, size: Double) {
        let ahead = PlanePoint.direction(bearing: bearing), right = PlanePoint.direction(bearing: bearing + 90)
        let hiding = size > 2.2 ? [] : Set(standing.filter { tree in
            let gap = tree.point - car
            let along = gap.x * ahead.x + gap.y * ahead.y, across = abs(gap.x * right.x + gap.y * right.y)
            return -18 * size < along && along < 2 * size && across < 5.5 * size
        }.map(\.key))
        for (trees, value) in [(lowered.subtracting(hiding), false), (hiding.subtracting(lowered), true)] {
            for tree in trees {
                map.setFeatureState(sourceId: tree.isOurs ? Self.trees : "trees", sourceLayerId: tree.isOurs ? nil : "tree", featureId: tree.id, state: ["low": value]) { _ in }
            }
        }
        lowered = hiding
    }

    // MARK: Sols

    /// Largeur en mètres, quel que soit le zoom.
    private static func meters(_ width: Double) -> [Any] {
        ["interpolate", ["exponential", 2], ["zoom"], 11, width * 0.02, 20, width * 10.3]
    }

    private static func fill(_ id: String, _ source: String, _ filter: [Any], _ color: UIColor, opacity: Any = 1) -> [String: Any] {
        ["id": id, "type": "fill", "source": "streets", "source-layer": source, "minzoom": 14, "slot": "bottom", "filter": filter,
         "paint": ["fill-color": StyleColor(color).rawValue, "fill-emissive-strength": 0.6, "fill-opacity": opacity] as [String: Any]]
    }

    private static func line(_ id: String, _ source: String, _ filter: [Any], _ color: UIColor, width: Double, blur: Double = 0) -> [String: Any] {
        ["id": id, "type": "line", "source": "streets", "source-layer": source, "minzoom": 14, "slot": "bottom", "filter": filter,
         "layout": ["line-cap": "round", "line-join": "round"],
         "paint": ["line-color": StyleColor(color).rawValue, "line-emissive-strength": 0.6, "line-width": meters(width),
                   "line-blur": blur > 0 ? meters(blur) : 0,
                   "line-opacity": ["interpolate", ["linear"], ["zoom"], 14, 0, 15, 1]] as [String: Any]]
    }

    /// Pavés autour des bâtiments, sauf dans les quartiers à jardins (voir `Gardens`).
    private static var paving: [String: Any] {
        var layer = line("ground-paving", "building", ["==", ["get", "underground"], "false"], MapTheme.current.paving, width: 76, blur: 30)
        var paint = layer["paint"] as? [String: Any] ?? [:]
        paint["line-opacity"] = ["interpolate", ["linear"], ["zoom"], 14, 0, 15, ["case", ["boolean", ["feature-state", "garden"], false], 0, 1]] as [Any]
        layer["paint"] = paint
        return layer
    }

    /// Champs : quatre verts voisins, pour deviner les parcelles sans cassure.
    private static var fields: [String: Any] {
        var layer = fill("ground-field", "landuse", ["match", ["get", "class"], ["agriculture", "scrub"], true, false], MapTheme.current.grass,
                         opacity: ["interpolate", ["linear"], ["zoom"], 14, 0, 15, 1] as [Any])
        let theme = MapTheme.current, tints = [theme.grass.mixed(with: theme.lawn, 0.5), theme.grass.mixed(with: theme.garden, 0.5), theme.grass.mixed(with: theme.land, 0.14), theme.lawn]
        var paint = layer["paint"] as? [String: Any] ?? [:]
        paint["fill-color"] = ["match", ["%", ["to-number", ["id"], 0], 4], 0, StyleColor(tints[0]).rawValue, 1, StyleColor(tints[1]).rawValue,
                               2, StyleColor(tints[2]).rawValue, StyleColor(tints[3]).rawValue] as [Any]
        layer["paint"] = paint
        return layer
    }

    private static var grounds: [[String: Any]] { [
        fields,
        fill("ground-parking", "landuse", ["==", ["get", "class"], "parking"], MapTheme.current.paving),
        // Le sol s'éclaircit en fondu près des immeubles : ni trait, ni bordure le long des routes.
        paving,
        // L'eau repasse par-dessus les pavés : sinon les péniches auraient un halo gris.
        fill("ground-water", "water", ["==", ["geometry-type"], "Polygon"], MapTheme.current.water),
        fill("ground-bridge", "structure", ["all", ["==", ["geometry-type"], "Polygon"], ["==", ["get", "class"], "land"]], MapTheme.current.plaza),
        fill("ground-lawn", "landuse", ["match", ["get", "class"], ["park", "grass", "cemetery"], true, false], MapTheme.current.lawn),
        fill("ground-grass", "landuse", ["==", ["get", "class"], "grass"], MapTheme.current.grass),
        fill("ground-wood", "landuse", ["==", ["get", "class"], "wood"], MapTheme.current.wood),
        fill("ground-garden", "landuse", ["match", ["get", "type"], ["garden", "playground"], true, false], MapTheme.current.garden),
        fill("ground-pitch", "landuse", ["==", ["get", "class"], "pitch"], MapTheme.current.pitch),
        line("ground-pitch-edge", "landuse", ["==", ["get", "class"], "pitch"], MapTheme.current.pitchLine, width: 0.7),
        // Pistes et voies d'avions : ni rues, ni eau.
        fill("ground-apron", "aeroway", ["all", ["==", ["geometry-type"], "Polygon"], ["match", ["get", "type"], ["runway", "taxiway", "apron", "helipad"], true, false]],
             MapTheme.current.taxiway),
        line("ground-taxiway", "aeroway", ["all", ["==", ["geometry-type"], "LineString"], ["==", ["get", "type"], "taxiway"]], MapTheme.current.taxiway, width: 20),
        line("ground-runway", "aeroway", ["all", ["==", ["geometry-type"], "LineString"], ["==", ["get", "type"], "runway"]], MapTheme.current.runway, width: 45),
        fill("ground-plaza", "road", ["all", ["==", ["geometry-type"], "Polygon"], ["match", ["get", "class"], ["pedestrian", "path"], true, false],
                                      ["!=", ["get", "type"], "platform"]], MapTheme.current.plaza),
        line("ground-path", "road", ["all", ["==", ["geometry-type"], "LineString"], ["==", ["get", "structure"], "none"],
                                     ["any", ["==", ["get", "class"], "pedestrian"],
                                      ["match", ["get", "type"], ["footway", "path", "track", "steps"], true, false]],
                                     ["!=", ["get", "type"], "platform"]], MapTheme.current.path, width: 3.2)
    ] }

    private static var hedges: [String: Any] { [
        "id": "park-hedges", "type": "fill-extrusion", "source": "streets", "source-layer": "structure", "minzoom": 15.5, "slot": "middle",
        "filter": ["all", ["==", ["get", "class"], "hedge"], ["==", ["geometry-type"], "LineString"]],
        "paint": ["fill-extrusion-color": StyleColor(MapTheme.current.hedge).rawValue, "fill-extrusion-height": 1.4,
                  "fill-extrusion-line-width": 1.6] as [String: Any]
    ] }

    /// De l'herbe par-dessus le halo que l'eau dessine autour de tout bassin, puis la piscine et sa margelle.
    private static var poolLayers: [[String: Any]] {
        [line("garden-pool-grass", "", [], MapTheme.current.lawn, width: 44, blur: 8),
         line("garden-pool-edge", "", [], MapTheme.current.plaza, width: 1.8),
         fill("garden-pool", "", [], MapTheme.current.water)].map { layer in
            var layer = layer
            for key in ["source-layer", "filter"] { layer[key] = nil }
            layer["source"] = pools
            return layer
        }
    }

    // MARK: Mobilier

    /// La carte vient de recevoir un morceau de rue ou de parc.
    func dataDidLoad() { hasNewData = true }

    /// Il reste quelque chose à lire ou à dessiner.
    var isWaiting: Bool { (hasNewData || isBusy) && map.cameraState.zoom > 15 }

    /// `isReady` : la ville est lue. Avant, un quartier sans maison connue passerait pour la campagne.
    func update(isReady: Bool = true, buildings: () -> [CityBuilding]) {
        guard map.layerExists(withId: Self.furniture), !isBusy, Date().timeIntervalSince(lastQuery) > (isHurried ? 0.4 : 3), map.cameraState.zoom > 15 else { return }
        let place = plane.point(map.cameraState.center)
        if !hasNewData, let lastPlace, (place - lastPlace).length < 250 { return }
        hasNewData = !isReady
        isBusy = true
        lastPlace = place
        lastQuery = Date()
        let plane = plane, buildings = buildings(), countryside = countryside, courtyards = courtyards, isPartial = isRestored && isHurried && !isReady
        Task { [weak self] in
            let parks = await self?.read("landuse", ["==", ["get", "class"], "park"]) ?? []
            let lines: [Any] = ["==", ["geometry-type"], "LineString"], walk: [Any] = ["match", ["get", "class"], ["path", "pedestrian"], true, false]
            let paths = await self?.read("road", ["all", lines, walk], parts: 4) ?? []
            let roads = await self?.read("road", ["all", lines, ["!", walk]], parts: 6) ?? []
            let hedges = await self?.read("structure", ["all", ["==", ["get", "class"], "hedge"], lines]) ?? []
            let fences = await self?.read("structure", ["match", ["get", "class"], ["fence", "gate"], true, false]) ?? []
            let water = await self?.read("water", ["==", ["geometry-type"], "Polygon"]) ?? []
            // Terrains qui ont déjà leur décor, ou qui n'en veulent pas.
            let grounds = await self?.read("landuse", ["match", ["get", "class"], ["pitch", "parking", "agriculture", "industrial", "cemetery", "airport", "sand"], true, false]) ?? []
            let rural = await self?.read("landuse", ["match", ["get", "class"], ["wood", "agriculture", "commercial_area", "school", "hospital"], true, false]) ?? []
            let greens = await self?.read("landuse", ["any", ["match", ["get", "class"], ["park", "grass", "cemetery", "wood"], true, false],
                                                      ["match", ["get", "type"], ["garden", "playground"], true, false]]) ?? []
            let trees = await self?.readTrees() ?? []
            let (items, lone, gardens, country, yards, screens, mapped) = await Task.detached(priority: .utility) {
                let green = ParkFurniture.rings(parks, plane), streets = ParkFurniture.lines(roads, plane)
                let items = ParkFurniture.place(parks: green, paths: ParkFurniture.lines(paths, plane), roads: streets,
                                                water: ParkFurniture.rings(water, plane), around: place)
                let closed = (green + ParkFurniture.rings(grounds, plane)).map { $0[0] }
                let mapped = trees.compactMap { tree -> Tree? in
                    guard case .point(let point)? = tree.queriedFeature.feature.geometry, case .number(let id)? = tree.queriedFeature.feature.identifier else { return nil }
                    return Tree(key: .init(id: String(Int(id)), isOurs: false), point: plane.point(point.coordinates))
                }
                let known = mapped.map(\.point)
                let streetsWithWidth = Self.roads(roads, plane)
                var gardens = Gardens.grow(buildings: buildings, roads: streetsWithWidth, closed: closed, water: ParkFurniture.rings(water, plane).map { $0[0] }, trees: known, around: place)
                func of(_ found: [QueriedSourceFeature], _ kinds: Set<String>) -> [[[PlanePoint]]] {
                    ParkFurniture.rings(found.filter { Self.kind($0).map(kinds.contains) ?? false }, plane)
                }
                gardens.plants += Countryside.plants(woods: of(rural, ["wood"]), fields: of(rural, ["agriculture"]).map { $0[0] }, roads: streetsWithWidth,
                                                     buildings: buildings, water: ParkFurniture.rings(water, plane).map { $0[0] }, around: place)
                var yards = courtyards
                if isReady {
                    yards.update(buildings: buildings, roads: streetsWithWidth,
                                 closed: closed + (ParkFurniture.rings(water, plane) + of(rural, ["commercial_area", "school", "hospital", "wood"])).map { $0[0] }, around: place)
                }
                let decor = yards.decor(buildings: buildings, villas: gardens.homes, taken: known + gardens.plants.map(\.point), around: place)
                gardens.plants += decor.plants
                gardens.fences = decor.hedges
                var country = countryside
                if isReady {
                    let size = 300.0
                    var seen: Set<Countryside.Cell> = []
                    for line in streets + ParkFurniture.lines(paths, plane) + (green + ParkFurniture.rings(rural + grounds, plane)).map({ $0[0] }) {
                        for (a, b) in zip(line, line.dropFirst()) {
                            let count = max(Int((b - a).length / 150), 1)
                            for i in 0...count { seen.insert(.init(a + (b - a) * (Double(i) / Double(count)), size)) }
                        }
                    }
                    country.update(buildings: buildings, highways: ParkFurniture.lines(roads.filter { Self.kind($0).map(Self.highways.contains) ?? false }, plane),
                                   fields: of(rural, ["wood", "agriculture"]).map { $0[0] },
                                   closed: of(grounds, ["airport", "sand"]).map { $0[0] }, works: (of(grounds, ["industrial"]) + of(rural, ["commercial_area"])).map { $0[0] },
                                   isKnown: { seen.contains(.init($0, size)) }, around: place)
                }
                let lawns = gardens.lawns.values.map { ($0, Outline.Box(around: $0).widened(by: 55)) }
                let areas = Self.areas(greens, plane)
                // La couleur du sol en ce point, dans l'ordre où la carte empile ses couches.
                func ground(_ p: PlanePoint) -> String? {
                    if let area = areas.first(where: { $0.box.contains(p) && Outline.contains(p, $0.outline) }) { return area.ground }
                    if yards.contains(p) { return "lawn" }
                    if country.grass.contains(.init(p, Countryside.step)) { return "grass" }
                    return lawns.contains { $0.1.contains(p) && Outline.distance(p, $0.0) < 55 } ? "lawn" : nil
                }
                // Contre la chaussée ou sur un pont, le trait mordrait sur la route : on s'arrête avant.
                let asphalt = Countryside.Asphalt(streetsWithWidth, around: place, radius: 800)
                func cover(_ found: [QueriedSourceFeature], margin: Double, reach: Double, otherwise: String?) -> [(String, [PlanePoint])] {
                    return ParkFurniture.lines(found, plane).filter { line in (line[line.count / 2] - place).length < 700 }
                        .flatMap { Countryside.split($0, outside: asphalt, margin: margin) }
                        .flatMap { Countryside.runs(along: $0, reach: reach, otherwise: otherwise, ground: ground) }
                }
                // Une haie ne se voit qu'en 3D : son trait à plat disparaît partout, même sur les pavés.
                let screens = cover(fences, margin: 3, reach: 8, otherwise: nil) + cover(hedges, margin: 1, reach: .infinity, otherwise: "paving")
                func numbered(_ found: [QueriedSourceFeature]) -> [(id: Double, points: [PlanePoint])] {
                    found.flatMap { item -> [(id: Double, points: [PlanePoint])] in
                        guard case .number(let id)? = item.queriedFeature.feature.identifier else { return [] }
                        return ParkFurniture.lines([item], plane).map { (id, $0) }
                    }
                }
                return (items, LonePaths.find(paths: numbered(paths), hedges: numbered(hedges), roads: streets, parks: green), gardens, country.grass == countryside.grass ? nil : (country, country.outlines()), yards.grass == courtyards.grass ? nil : (yards, yards.outlines()), screens, mapped.filter { ($0.point - place).length < 700 })
            }.value
            guard !isPartial else { self?.isBusy = false; self?.hasNewData = true; return }
            self?.standing = mapped + gardens.plants.map { Tree(key: .init(id: Self.name($0), isOurs: true), point: $0.point) }
            self?.show(screens)
            if let country { self?.countryside = country.0; self?.show(country.1, in: Self.country) }
            if let yards { self?.courtyards = yards.0; self?.show(yards.1, in: Self.yards) }
            self?.hide(lone)
            self?.show(gardens)
            if let self, isReady { Self.remembered = (plane.origin, gardens, self.countryside, self.courtyards) }
            self?.show(items)
            if isReady { self?.isDrawn = true }
        }
    }

    /// Espaces verts de la carte et leur couleur, celui du dessus en premier (même ordre que `grounds`).
    private nonisolated static func areas(_ found: [QueriedSourceFeature], _ plane: LocalPlane) -> [(ground: String, outline: [PlanePoint], box: Outline.Box)] {
        let order = ["garden", "wood", "grass", "lawn"]
        return found.flatMap { item -> [(ground: String, outline: [PlanePoint], box: Outline.Box)] in
            var type: String?
            if case .string(let value)?? = item.queriedFeature.feature.properties?["type"] { type = value }
            let kind = kind(item)
            let ground = type == "garden" || type == "playground" ? "garden" : kind == "wood" || kind == "grass" ? kind! : "lawn"
            return ParkFurniture.rings([item], plane).map { (ground, $0[0], Outline.Box(around: $0[0])) }
        }.sorted { order.firstIndex(of: $0.ground)! < order.firstIndex(of: $1.ground)! }
    }

    /// Au fond d'une cour dont la carte ne dit rien d'autre, un bout de chemin ou une haie a l'air d'une erreur.
    private func hide(_ lone: LonePaths) {
        guard lone != hidden else { return }
        hidden = lone
        for (layer, ids) in [("ground-path", lone.paths), ("park-hedges", lone.hedges)] {
            guard let filter = (Self.grounds + [Self.hedges]).first(where: { $0["id"] as? String == layer })?["filter"] else { continue }
            let shown: [Any] = ["match", ["to-number", ["id"], 0], ids.sorted(), false, true]
            try? map.setLayerProperty(for: layer, property: "filter", value: ids.isEmpty ? filter : ["all", filter, shown] as [Any])
        }
    }

    /// Lit une couche en plusieurs petites parts espacées : d'un seul bloc, la lecture figerait une image.
    private func read(_ layer: String, _ filter: [Any], parts: Int = 1) async -> [QueriedSourceFeature] {
        var all: [QueriedSourceFeature] = []
        for part in 0..<parts {
            let share: [Any] = parts == 1 ? filter : ["all", filter, ["==", ["%", ["to-number", ["id"], 0], parts], part]]
            all += await withCheckedContinuation { done in
                map.querySourceFeatures(for: "streets", options: SourceQueryOptions(sourceLayerIds: [layer], filter: share)) {
                    done.resume(returning: (try? $0.get()) ?? [])
                }
            }
            try? await Task.sleep(for: .milliseconds(isHurried ? 4 : 25))
        }
        return all
    }

    private nonisolated static let highways: Set = ["motorway", "motorway_link", "trunk", "trunk_link"]

    private nonisolated static func kind(_ feature: QueriedSourceFeature) -> String? {
        if case .string(let kind)?? = feature.queriedFeature.feature.properties?["class"] { kind } else { nil }
    }

    private func show(_ screens: [(ground: String, line: [PlanePoint])]) {
        map.updateGeoJSONSource(withId: Self.screens, geoJSON: .featureCollection(FeatureCollection(features: screens.map {
            var feature = Feature(geometry: .lineString(LineString($0.line.map(plane.coordinate))))
            feature.properties = ["ground": .string($0.ground)]
            return feature
        })))
    }

    private func show(_ outlines: [[[PlanePoint]]], in source: String) {
        map.updateGeoJSONSource(withId: source, geoJSON: .featureCollection(FeatureCollection(features: outlines.map { rings in
            Feature(geometry: .polygon(Polygon(rings.map { ring in (ring + [ring[0]]).map(plane.coordinate) })))
        })))
    }

    /// Rues et allées, avec la moitié de leur largeur. Seules les vraies rues sont bordées de haies.
    private nonisolated static func roads(_ features: [QueriedSourceFeature], _ plane: LocalPlane) -> [Gardens.Road] {
        features.flatMap { feature -> [Gardens.Road] in
            guard case .string(let kind)?? = feature.queriedFeature.feature.properties?["class"] else { return [] }
            let half = switch kind {
            case "motorway", "trunk": 9.0
            case "primary", "secondary", "tertiary": 6.0
            case "street", "street_limited": 4.2
            default: 2.2
            }
            return ParkFurniture.lines([feature], plane).map { .init(points: $0, half: half, hasHedge: ["street", "street_limited", "tertiary"].contains(kind)) }
        }
    }

    /// Arbres que la carte connaît déjà.
    private func readTrees() async -> [QueriedSourceFeature] {
        guard map.sourceExists(withId: "trees") else { return [] }
        return await withCheckedContinuation { done in
            map.querySourceFeatures(for: "trees", options: SourceQueryOptions(sourceLayerIds: ["tree"], filter: true)) {
                done.resume(returning: (try? $0.get()) ?? [])
            }
        }
    }

    /// Un arbre garde le même nom d'une lecture à l'autre : il reste bas s'il l'était.
    private nonisolated static func name(_ plant: Gardens.Plant) -> String { String(Int((plant.point.x * 10).rounded()) &* 1_000_003 ^ Int((plant.point.y * 10).rounded())) }

    private func show(_ gardens: Gardens) {
        for (id, outline) in gardens.lawns { soils[id] = (outline, true) }
        for (id, outline) in gardens.edges { soils[id] = (outline, false) }
        for id in gardens.others where gardens.edges[id] == nil { soils[id] = nil }
        if let lastPlace { soils = soils.filter { ($0.value.outline[0] - lastPlace).length < 1600 } }
        map.updateGeoJSONSource(withId: Self.gardens, geoJSON: .featureCollection(FeatureCollection(features: soils.values.map { soil in
            var feature = Feature(geometry: .lineString(LineString((soil.outline + [soil.outline[0]]).map(plane.coordinate))))
            feature.properties = ["lawn": .boolean(soil.isLawn)]
            return feature
        })))
        for (ids, value) in [(gardens.homes, true), (gardens.others, false)] {
            for id in ids where hasGarden[id] ?? false != value {
                hasGarden[id] = value
                map.setFeatureState(sourceId: "streets", sourceLayerId: "building", featureId: String(Int(id)), state: ["garden": value]) { _ in }
            }
        }
        map.updateGeoJSONSource(withId: Self.trees, geoJSON: .featureCollection(FeatureCollection(features: gardens.plants.map {
            var feature = Feature(geometry: .point(Point(plane.coordinate($0.point))))
            feature.properties = ["model": .string($0.model), "bearing": .number($0.bearing), "size": .number($0.size)]
            feature.identifier = .string(Self.name($0))
            return feature
        })))
        map.updateGeoJSONSource(withId: Self.hedgerows, geoJSON: .featureCollection(FeatureCollection(features: [(gardens.hedges, 1.6), (gardens.fences, 0.8)].flatMap { lines, width in
            lines.map {
                var feature = Feature(geometry: .lineString(LineString($0.map(plane.coordinate))))
                feature.properties = ["width": .number(width)]
                return feature
            }
        })))
        map.updateGeoJSONSource(withId: Self.pools, geoJSON: .featureCollection(FeatureCollection(features: gardens.pools.map {
            let ring = $0.map(plane.coordinate)
            return Feature(geometry: .polygon(Polygon([ring + [ring[0]]])))
        })))
    }

    private func show(_ items: [ParkFurniture]) {
        isBusy = false
        map.updateGeoJSONSource(withId: Self.furniture, geoJSON: .featureCollection(FeatureCollection(features: items.map {
            var feature = Feature(geometry: .point(Point(plane.coordinate($0.point))))
            feature.properties = ["model": .string($0.model), "bearing": .number($0.bearing), "size": .number($0.size)]
            return feature
        })))
    }
}

/// Objet posé dans un parc. Les emplacements sont inventés, mais toujours les mêmes à un endroit donné.
struct ParkFurniture {
    var model: String
    var point: PlanePoint
    var bearing = 0.0
    var size = 1.0

    static func place(parks: [[[PlanePoint]]], paths: [[PlanePoint]], roads: [[PlanePoint]] = [],
                      water: [[[PlanePoint]]] = [], around place: PlanePoint, radius: Double = 600) -> [ParkFurniture] {
        func cell(_ p: PlanePoint, _ size: Double = 16) -> SIMD2<Int32> { .init(Int32((p.x / size).rounded(.down)), Int32((p.y / size).rounded(.down))) }
        // Large marge autour des rues : la carte n'en donne que l'axe.
        var busy = Set<SIMD2<Int32>>()
        for road in roads {
            for (a, b) in zip(road, road.dropFirst()) where (a - place).length < radius + 200 {
                let length = (b - a).length
                for d in stride(from: 0, through: length, by: 4) {
                    let c = cell(a + (b - a) * (d / max(length, 0.1)), 7)
                    for x in -2...2 { for y in -2...2 { busy.insert(c &+ .init(Int32(x), Int32(y))) } }
                }
            }
        }
        let basins = water.filter { 12...1500 ~= Outline.area($0[0]) }
        func inPark(_ p: PlanePoint) -> Bool {
            parks.contains { rings in Outline.contains(p, rings[0]) && !rings.dropFirst().contains { Outline.contains(p, $0) } }
        }
        func inside(_ p: PlanePoint) -> Bool {
            !busy.contains(cell(p, 7)) && !basins.contains { Outline.contains(p, $0[0]) } && inPark(p)
        }
        // Chemins rangés par cases de 16 m, pour savoir vite si un point en est trop près.
        var near: [SIMD2<Int32>: [PlanePoint]] = [:]
        var spots: [(point: PlanePoint, along: PlanePoint)] = []
        for path in paths {
            for (a, b) in zip(path, path.dropFirst()) {
                let length = (b - a).length
                guard length > 0.5, (a - place).length < radius + 200 else { continue }
                let along = (b - a) * (1 / length)
                for d in stride(from: 0, through: length, by: 2) { let p = a + along * d; near[cell(p), default: []].append(p) }
                if length > 12 { for d in stride(from: 6, to: length - 5, by: 24) { spots.append((a + along * d, along)) } }
            }
        }
        func distanceToPath(_ p: PlanePoint) -> Double {
            let c = cell(p); var best = 99.0
            for x in -1...1 { for y in -1...1 { for q in near[c &+ .init(Int32(x), Int32(y))] ?? [] { best = min(best, (q - p).length) } } }
            return best
        }
        var items: [ParkFurniture] = [], taken = Set<SIMD2<Int32>>()
        // Bancs au bord des allées, tournés vers elles.
        for spot in spots where (spot.point - place).length < radius {
            let side = PlanePoint(x: spot.along.y, y: -spot.along.x), p = spot.point + side * 3.8
            guard inside(p), distanceToPath(p) > 2.6, taken.insert(cell(p, 9)).inserted else { continue }
            items.append(.init(model: "park-bench", point: p, bearing: side.bearing, size: 1.6))
        }
        // Une fontaine au milieu des vrais bassins, mais une seule par parc : la plus grande.
        for basin in basins.sorted(by: { Outline.area($0[0]) > Outline.area($1[0]) }) {
            let center = Outline.center(basin[0])
            guard (center - place).length < radius, Outline.contains(center, basin[0]), inPark(center),
                  !items.contains(where: { $0.model == "park-fountain" && ($0.point - center).length < 150 }), taken.insert(cell(center, 9)).inserted else { continue }
            items.append(.init(model: "park-fountain", point: center, size: min(max((Outline.area(basin[0]) / .pi).squareRoot() / 5, 0.6), 1.6)))
        }
        for rings in parks {
            let xs = rings[0].map(\.x), ys = rings[0].map(\.y), area = Outline.area(rings[0])
            guard area > 150, let x0 = xs.min(), let x1 = xs.max(), let y0 = ys.min(), let y1 = ys.max() else { continue }
            let step = 11.0
            var gx = max((x0 / step).rounded(.up), ((place.x - radius) / step).rounded())
            while gx * step < min(x1, place.x + radius) {
                var gy = max((y0 / step).rounded(.up), ((place.y - radius) / step).rounded())
                while gy * step < min(y1, place.y + radius) {
                    var h = UInt64(bitPattern: Int64(gx) &* 73_856_093 ^ Int64(gy) &* 19_349_663) &* 0x9E37_79B9_7F4A_7C15
                    h ^= h >> 29
                    let p = PlanePoint(x: gx * step + Double(h % 70) / 10, y: gy * step + Double(h / 70 % 70) / 10), draw = h / 4900 % 10
                    gy += 1
                    guard draw < 5, inside(p), distanceToPath(p) > 4, taken.insert(cell(p, 9)).inserted else { continue }
                    items.append(.init(model: draw == 0 ? "park-flowers" : "park-bush", point: p, bearing: Double(h % 360), size: 1.3 + Double(h % 7) / 10))
                }
                gx += 1
            }
        }
        return items
    }

    static func rings(_ features: [QueriedSourceFeature], _ plane: LocalPlane) -> [[[PlanePoint]]] {
        features.flatMap { feature -> [Polygon] in
            switch feature.queriedFeature.feature.geometry {
            case .polygon(let polygon): [polygon]
            case .multiPolygon(let group): group.polygons
            default: []
            }
        }.map { $0.coordinates.map { $0.dropLast().map(plane.point) } }.filter { ($0.first?.count ?? 0) > 2 }
    }

    static func lines(_ features: [QueriedSourceFeature], _ plane: LocalPlane) -> [[PlanePoint]] {
        features.flatMap { feature -> [[CLLocationCoordinate2D]] in
            switch feature.queriedFeature.feature.geometry {
            case .lineString(let line): [line.coordinates]
            case .multiLineString(let group): group.coordinates
            default: []
            }
        }.map { $0.map(plane.point) }
    }
}
