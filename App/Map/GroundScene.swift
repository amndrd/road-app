@_spi(Experimental) import MapboxMaps // pour les modèles 3D du mobilier
import UIKit

/// Habille le sol : pavés autour des immeubles, places, allées et pelouses, puis buissons, bancs et fontaines dans les parcs.
@MainActor
final class GroundScene {
    private static let furniture = "park-furniture", gardens = "garden-ground", trees = "garden-trees", hedgerows = "garden-hedges", pools = "garden-pools"
    private static let models = ["park-bush", "park-flowers", "park-bench", "park-fountain"]

    private let map: MapboxMap
    private let plane: LocalPlane
    private var lastPlace: PlanePoint?
    private var lastQuery = Date.distantPast
    private var hasNewData = true
    private var isBusy = false
    private var hidden = LonePaths()
    /// Bâtiments déjà déclarés avec ou sans jardin.
    private var hasGarden: [Double: Bool] = [:]
    /// Sols déjà dessinés, gardés tant qu'ils restent en vue.
    private var soils: [Double: (outline: [PlanePoint], isLawn: Bool)] = [:]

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
            "paint": ["model-scale": [["get", "size"], ["get", "size"], ["get", "size"]],
                      "model-rotation": [0, 0, ["get", "bearing"]] as [Any],
                      "model-opacity": ["interpolate", ["linear"], ["zoom"], 15, 0, 15.7, 1] as [Any],
                      "model-cast-shadows": true] as [String: Any]
        ], layerPosition: .below(MapScene.ID.buildings))
        for layer in Self.poolLayers.reversed() { try map.addLayer(with: layer, layerPosition: .above("ground-bridge")) }
        var hedgerow = Self.hedges
        for key in ["source-layer", "filter"] { hedgerow[key] = nil }
        (hedgerow["id"], hedgerow["source"]) = (Self.hedgerows, Self.hedgerows)
        try map.addLayer(with: hedgerow, layerPosition: .below(MapScene.ID.buildings))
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

    private static var grounds: [[String: Any]] { [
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

    func update(buildings: () -> [CityBuilding]) {
        guard map.layerExists(withId: Self.furniture), !isBusy, Date().timeIntervalSince(lastQuery) > 3, map.cameraState.zoom > 15 else { return }
        let place = plane.point(map.cameraState.center)
        if !hasNewData, let lastPlace, (place - lastPlace).length < 250 { return }
        hasNewData = false
        isBusy = true
        lastPlace = place
        lastQuery = Date()
        let plane = plane, buildings = buildings()
        Task { [weak self] in
            let parks = await self?.read("landuse", ["==", ["get", "class"], "park"]) ?? []
            let lines: [Any] = ["==", ["geometry-type"], "LineString"], walk: [Any] = ["match", ["get", "class"], ["path", "pedestrian"], true, false]
            let paths = await self?.read("road", ["all", lines, walk], parts: 4) ?? []
            let roads = await self?.read("road", ["all", lines, ["!", walk]], parts: 6) ?? []
            let hedges = await self?.read("structure", ["all", ["==", ["get", "class"], "hedge"], lines]) ?? []
            let water = await self?.read("water", ["==", ["geometry-type"], "Polygon"]) ?? []
            // Terrains qui ont déjà leur décor, ou qui n'en veulent pas.
            let grounds = await self?.read("landuse", ["match", ["get", "class"], ["pitch", "parking", "agriculture", "industrial", "cemetery", "airport", "sand"], true, false]) ?? []
            let trees = await self?.readTrees() ?? []
            let (items, lone, gardens) = await Task.detached(priority: .utility) {
                let green = ParkFurniture.rings(parks, plane), streets = ParkFurniture.lines(roads, plane)
                let items = ParkFurniture.place(parks: green, paths: ParkFurniture.lines(paths, plane), roads: streets,
                                                water: ParkFurniture.rings(water, plane), around: place)
                let closed = (green + ParkFurniture.rings(grounds, plane)).map { $0[0] }
                let known = trees.compactMap { tree -> PlanePoint? in
                    if case .point(let point)? = tree.queriedFeature.feature.geometry { plane.point(point.coordinates) } else { nil }
                }
                let gardens = Gardens.grow(buildings: buildings, roads: Self.roads(roads, plane), closed: closed, water: ParkFurniture.rings(water, plane).map { $0[0] }, trees: known, around: place)
                func numbered(_ found: [QueriedSourceFeature]) -> [(id: Double, points: [PlanePoint])] {
                    found.flatMap { item -> [(id: Double, points: [PlanePoint])] in
                        guard case .number(let id)? = item.queriedFeature.feature.identifier else { return [] }
                        return ParkFurniture.lines([item], plane).map { (id, $0) }
                    }
                }
                return (items, LonePaths.find(paths: numbered(paths), hedges: numbered(hedges), roads: streets, parks: green), gardens)
            }.value
            self?.hide(lone)
            self?.show(gardens)
            self?.show(items)
        }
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
            try? await Task.sleep(for: .milliseconds(25))
        }
        return all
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
            return feature
        })))
        map.updateGeoJSONSource(withId: Self.hedgerows, geoJSON: .featureCollection(FeatureCollection(features: gardens.hedges.map {
            Feature(geometry: .lineString(LineString($0.map(plane.coordinate))))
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
        // Une fontaine au milieu des vrais bassins.
        for basin in basins {
            let center = Outline.center(basin[0])
            guard (center - place).length < radius, Outline.contains(center, basin[0]), inPark(center),
                  // La carte coupe parfois un bassin en deux : une seule fontaine quand même.
                  !items.contains(where: { $0.model == "park-fountain" && ($0.point - center).length < 30 }), taken.insert(cell(center, 9)).inserted else { continue }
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
