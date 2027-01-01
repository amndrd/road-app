@_spi(Experimental) import MapboxMaps // pour la table de couleurs
import UIKit

/// Dessine sur la carte tout ce qui bouge : voiture, itinéraire restant, étiquettes et caméra.
@MainActor
final class MapScene {
    enum ID {
        static let route = "route", routeLine = "route-line"
        static let car = "car", carLayer = "car-layer", carGhost = "car-ghost", carModel = "car-model"
        static let position = "position", puckLayer = "puck", glowLayer = "car-glow", streetLayer = "current-street"
        static let arrows = "arrows", turns = "turns"
        static let buildings = "buildings", sideStreets = "side-streets", trees = "city-trees"
        static let detailedRoads = "detailed-roads"
        static let trail = "trail", underCar = "under-car"
    }

    /// Transparence mesurée sur la vidéo : on voit la moitié de la voiture à travers le pont.
    static let hiddenCarOpacity = 0.5
    /// Longueur de la trace qui s'efface, en mètres.
    private static let trailLength = 70.0
    /// La voiture est dessinée plus grande que nature, pour rester lisible.
    static let carMagnification = 3.8

    /// Taille constante à l'écran en reculant ; grossit un peu en s'approchant.
    static func magnification(at zoom: Double) -> Double {
        let far = pow(2, CameraRig.driveZoom - max(zoom, 14))
        guard zoom > CameraRig.driveZoom else { return carMagnification * far }
        let t = (1 - pow(0.5, min(zoom, 20) - CameraRig.driveZoom)) / 0.75
        return carMagnification * (1 - t / 2)
    }

    /// Le ruban flotte un peu au-dessus de la route, pour ne pas se confondre avec elle.
    private static let clearance = 0.4

    private let map: MapboxMap
    private let theme: MapTheme
    private var city: CityScene?
    private var ground: GroundScene?
    private var water: WaterScene?
    private var streets: StreetScene?
    /// Absent en balade libre.
    private let path: RoutePath?
    private let plane: LocalPlane
    private weak var controller: DriveController?
    private var roads: RoadReader?
    private var surfaces = RoadSurfaces()
    private var freeTrail = FreeTrail()
    private let arrows: [TurnArrow]
    private let padding: UIEdgeInsets
    private let height: Double
    private var drawnBlend: Double?
    private var drawnArrows: Int?
    private var drawnTurns: Int?
    private var drawnStreet: String?
    private var heights = RouteHeights()
    private var carHeight: Double?
    private var glow = 1.0
    private var wheels = WheelSpin()
    private var drawnDistance: Double?
    private var drawnProfile: [Double] = []
    private var lastHeightQuery = Date.distantPast
    private var lastHeightDistance = -Double.infinity
    private var nudge = 0.0
    /// Inclinaison à retrouver en se rapprochant, quand le recul a aplati la vue.
    private var tiltToRestore: Double?
    private var last: (frame: DriveEngine.Frame, rig: CameraRig, style: CarStyle)?
    /// Ce qui est déjà à l'écran : on ne redessine que ce qui change.
    private var drawnCar: Look?
    private var drawnRoute: Look?
    private var heightsVersion = 0
    private var settling: Task<Void, Never>?
    private var registeredImages: Set<String> = []
    private var layerOrder = LayerOrder(wanted: [])
    private var lastOrderCheck = Date.distantPast
    private var detail = MapDetail.normal
    private var retry: Task<Void, Never>?
    /// La ville, les jardins et les rues sont à l'écran : on peut montrer la carte.
    private(set) var isReady = false
    private var idle: AnyCancelable?
    private var isIdle = false
    private var seenTiles: Set<String> = []
    /// Façades et jardins apparaissent ensemble, en fondu : de 0 à 1.
    private var presence = 0.0

    init(map: MapboxMap, controller: DriveController, theme: MapTheme, size: CGSize) {
        self.map = map
        self.theme = theme
        path = controller.path
        plane = controller.plane
        self.controller = controller
        if controller.isLive { roads = RoadReader(map: map, plane: plane) }
        arrows = controller.arrows
        height = size.height
        // Voiture au tiers bas de l'écran : on voit loin devant.
        padding = UIEdgeInsets(top: size.height * 0.36, left: 0, bottom: 0, right: 0)
        attempt { try map.setStyleImportColorTheme(importId: "basemap", colorTheme: ColorTheme(uiimage: MapPalette.table(theme.palette))) }
        attempt { ground = try GroundScene(map: map, plane: plane) }
        attempt { streets = try StreetScene(map: map, plane: plane) }
        streets?.onKerbs = { [weak self] in self?.whenShown?.use($0) }
        attempt { water = try WaterScene(map: map) }
        attempt { city = try CityScene(map: map, plane: plane) }
        city?.onBuildings = { [weak self] in
            self?.ground?.dataDidLoad()
            self?.readAgainSoon()
        }
        attempt { try FarScene.add(to: map, below: ID.glowLayer) }
        // Une carte plate, même de très loin : pas de globe.
        attempt { try map.setProjection(StyleProjection(name: .mercator)) }
        layerOrder = LayerOrder(wanted: map.allLayerIdentifiers.map(\.id))
        show(Appearance.shared.detail)
        prepare()
    }

    /// Attend que tout soit en place, puis montre façades et jardins d'un seul fondu. Sans réseau, on n'attend pas indéfiniment.
    private func prepare() {
        Task { [weak self] in
            for _ in 0..<80 {
                try? await Task.sleep(for: .milliseconds(100))
                guard let self else { return }
                // Cachée sous la carte d'un autre style, la ville n'a pas besoin de fondu.
                if presence == 0, let visible = controller?.scene, visible !== self {
                    (presence, drawnBlend) = (1, nil)
                    redraw()
                }
                if isComplete { break }
            }
            // La carte finit de dessiner ce qu'elle vient de recevoir : les arbres arrivent en dernier.
            let isHidden = self?.presence == 1
            self?.waitForIdle()
            for _ in 0..<(isHidden ? 15 : 3) where self?.isIdle != true { try? await Task.sleep(for: .milliseconds(100)) }
            self?.isReady = true
            for step in 1...15 where !isHidden {
                guard let self else { return }
                presence = Double(step) / 15
                drawnBlend = nil
                redraw()
                try? await Task.sleep(for: .milliseconds(33))
            }
            self?.city?.isHurried = false
            self?.ground?.isHurried = false
            self?.streets?.isHurried = false
        }
    }

    private func waitForIdle() {
        idle = map.onMapIdle.observeNext { [weak self] _ in self?.isIdle = true }
    }

    private var isComplete: Bool {
        guard let city, city.isDrawn else { return false }
        return (ground?.isDrawn ?? true || map.cameraState.zoom <= 15) && (streets?.isDrawn ?? true || city.buildings.isEmpty)
    }

    /// Change le niveau de détail sans recharger la carte.
    func show(_ detail: MapDetail) {
        self.detail = detail
        if let data = try? JSONEncoder().encode(DriveMapView.simpleHeight(hasFacades: detail.hasFacades)), let height = try? JSONSerialization.jsonObject(with: data) {
            try? map.setLayerProperty(for: ID.buildings, property: "fill-extrusion-height", value: height)
        }
        for layer in detail.layers {
            attempt { try map.setLayerProperty(for: layer.id, property: "visibility", value: layer.isVisible ? "visible" : "none") }
        }
        drawnBlend = nil // les façades suivent au prochain dessin
        redraw()
    }

    /// Quatre fois par seconde au plus : la lecture est rapide, et il n'y a presque jamais rien à déplacer.
    private func keepLayerOrder() {
        guard Date().timeIntervalSince(lastOrderCheck) > 0.25 else { return }
        lastOrderCheck = Date()
        for move in layerOrder.moves(from: map.allLayerIdentifiers.map(\.id)) {
            attempt { try map.moveLayer(withId: move.id, to: .above(move.above)) }
        }
    }

    var currentView: CameraRig.View {
        let state = map.cameraState
        return .init(center: state.center, zoom: state.zoom, bearing: state.bearing, pitch: state.pitch)
    }

    /// Une carte qui se prépare ne connaît encore que des bouts de rues : elle ne guide pas la voiture.
    private var whenShown: DriveController? { controller?.scene === self ? controller : nil }

    /// Se cale sur l'autre carte, quand l'utilisateur explore librement.
    func show(_ view: CameraRig.View) {
        map.setCamera(to: CameraOptions(center: view.center, padding: padding, zoom: view.zoom, bearing: view.bearing, pitch: view.pitch))
        ground?.update(isReady: city?.isSettled ?? true) { [city] in city?.drawn ?? [] }
        city?.lookAround()
        streets?.update { [city] in city?.buildings ?? [] }
    }

    func draw(_ frame: DriveEngine.Frame, rig: CameraRig, style: CarStyle) {
        last = (frame, rig, style)
        keepLayerOrder()
        if abs(frame.distance - lastHeightDistance) > 25 { readHeights(around: frame.distance) }
        roads?.update(around: plane.point(frame.car.coordinate)) { [weak self] in self?.whenShown?.use($0) }
        var look = Look(distance: frame.distance, bearing: frame.car.bearing, presence: rig.carPresence, style: style,
                        nudge: nudge, heights: heightsVersion, zoom: 0, street: frame.street)
        attempt {
            if drawnCar != look {
                drawnCar = look
                try drawCar(frame, rig: rig, style: style)
            }
            look.zoom = (Double(map.cameraState.zoom) * 50).rounded()
            look.nudge = 0
            if drawnRoute != look {
                drawnRoute = look
                try drawRoute(frame, rig: rig, style: style)
            }
            if drawnBlend != rig.blend { try drawBlend(rig) }
        }
    }

    private struct Look: Equatable {
        var distance: Double, bearing: Double, presence: Double
        var style: CarStyle
        var nudge: Double
        var heights: Int
        var zoom: Double
        var street: String
    }

    // MARK: Caméra

    func follow(_ frame: DriveEngine.Frame, rig: CameraRig) {
        tiltToRestore = nil
        let view = rig.view(behind: frame.car.coordinate, bearing: frame.cameraBearing)
        map.setCamera(to: CameraOptions(center: view.center, padding: padding, zoom: view.zoom,
                                        bearing: view.bearing, pitch: view.pitch))
        ground?.update(isReady: city?.isSettled ?? true) { [city] in city?.drawn ?? [] }
        city?.lookAround()
        streets?.update { [city] in city?.buildings ?? [] }
        water?.update()
    }

    /// Déplace la carte librement, le point touché restant sous le doigt.
    func move(by step: MapGesture.Step, canTilt: Bool) {
        defer {
            ground?.update(isReady: city?.isSettled ?? true) { [city] in city?.drawn ?? [] }
            city?.lookAround()
            streets?.update { [city] in city?.buildings ?? [] }
        }
        let state = map.cameraState
        if step.kind == .tilt {
            guard canTilt else { return }
            tiltToRestore = nil
            map.setCamera(to: CameraOptions(pitch: min(max(state.pitch + step.tilt, 0), CameraRig.steepest(at: state.zoom))))
            return
        }
        // Près de l'horizon, un centimètre à l'écran vaut des kilomètres : on agit comme si le doigt était plus bas.
        let lowest = height * 0.45 * min(state.pitch / CameraRig.drivePitch, 1)
        let shift = max(lowest - min(step.from.y, step.to.y), 0)
        let from = CGPoint(x: step.from.x, y: step.from.y + shift), to = CGPoint(x: step.to.x, y: step.to.y + shift)
        if from != to { map.setCamera(to: map.dragCameraOptions(from: from, to: to)) }
        guard step.zoom != 0 || step.rotation != 0 else { return }
        let zoom = min(max(state.zoom + step.zoom, CameraRig.zoomLimits.lowerBound), CameraRig.zoomLimits.upperBound)
        map.setCamera(to: CameraOptions(anchor: to, zoom: zoom, bearing: Angle.normalized(state.bearing - step.rotation)))
        let wanted = tiltToRestore ?? state.pitch, pitch = min(wanted, CameraRig.steepest(at: zoom))
        tiltToRestore = pitch < wanted ? wanted : nil
        if abs(pitch - state.pitch) > 0.01 { map.setCamera(to: CameraOptions(pitch: pitch)) }
    }

    func lean(towards pitch: Double, by dt: TimeInterval) {
        let now = Double(map.cameraState.pitch), most = CameraRig.steepest(at: map.cameraState.zoom)
        tiltToRestore = pitch > most ? pitch : nil
        let pitch = min(pitch, most)
        map.setCamera(to: CameraOptions(pitch: now + (pitch - now) * (1 - exp(-dt / 0.22))))
    }

    // MARK: Éléments

    private static let wheelNodes = ["wheel_fl", "wheel_fr", "wheel_rl", "wheel_rr"]

    static func model(for car: CarPose, style: CarStyle, wheelAngle: Double, nudge: Double) -> [String: Any]? {
        guard let url = style.model.url else { return nil }
        // L'avant du modèle pointe à l'opposé du nord, d'où les 180°.
        return ["uri": url.absoluteString,
                "position": [car.coordinate.longitude, car.coordinate.latitude],
                // À l'arrêt, Mapbox n'applique une nouvelle hauteur que si le modèle change : `nudge` est un écart invisible.
                "orientation": [0, 0, car.bearing + 180 + nudge],
                "materialOverrides": style.colors.mapValues { color in
                    ["model-color": StyleColor(UIColor(hex: color)).rawValue, "model-color-mix-intensity": 1] as [String: Any]
                },
                "nodeOverrides": Dictionary(uniqueKeysWithValues: wheelNodes.map { ($0, ["orientation": [wheelAngle, 0, 0]]) })]
    }

    private func drawCar(_ frame: DriveEngine.Frame, rig: CameraRig, style: CarStyle) throws {
        // La hauteur change en douceur, sauf à l'arrêt où il n'y a plus d'image pour l'animer.
        let (height, isCovered) = roadLevel(under: frame)
        // Vu de derrière et d'en haut, un pont cache la voiture quand elle en ressort : on regarde donc un peu en arrière.
        let lit = isCovered ? 0.0 : 1.0
        glow = drawnDistance == frame.distance ? lit : glow + (lit - glow) * 0.12
        carHeight = drawnDistance == frame.distance ? height : (carHeight ?? height) + (height - (carHeight ?? height)) * 0.15
        drawnDistance = frame.distance
        ground?.clearView(of: plane.point(frame.car.coordinate), bearing: frame.cameraBearing + rig.turn,
                          size: Self.magnification(at: Double(map.cameraState.zoom)) / Self.carMagnification)
        let translation: [Double] = [0, 0, carHeight ?? height]
        for layer in [ID.carLayer, ID.carGhost] {
            try map.setLayerProperty(for: layer, property: "model-translation", value: translation)
        }
        wheels.roll(to: frame.distance, radius: style.model.wheelRadius * Self.carMagnification)
        if let model = Self.model(for: frame.car, style: style, wheelAngle: wheels.angle, nudge: nudge) {
            try map.setSourceProperty(for: ID.car, property: "models", value: [ID.carModel: model])
        }
        if path == nil { freeTrail.add(plane.point(frame.car.coordinate), height: carHeight ?? 0) }
        let street = frame.street
        if drawnStreet != street {
            drawnStreet = street
            try map.updateLayer(withId: ID.sideStreets, type: SymbolLayer.self) { $0.filter = Self.sideStreets(except: street) }
        }
        var feature = Feature(geometry: .point(Point(frame.car.coordinate)))
        feature.properties = ["bearing": .number(frame.car.bearing),
                              "height": .number(carHeight ?? 0),
                              "glow": .number(0.45 * glow * rig.carPresence),
                              "street": .string(street.isEmpty ? "" : register("street-\(street)") { MapBadges.street(StreetName.short(street), theme) })]
        map.updateGeoJSONSource(withId: ID.position, geoJSON: .feature(feature))
    }

    /// Hauteur de la route sous la voiture, et si une autre route passe au-dessus.
    private func roadLevel(under frame: DriveEngine.Frame) -> (height: Double, isCovered: Bool) {
        guard path == nil else { return (heights.height(at: frame.distance), heights.isCovered(at: frame.distance - 8)) }
        // Sans itinéraire, on reste au niveau où l'on roulait déjà : on ne grimpe pas sur le pont qu'on croise.
        let levels = surfaces.heights(at: plane.point(frame.car.coordinate)), now = carHeight ?? 0
        guard let height = levels.min(by: { abs($0 - now) < abs($1 - now) }) else { return (now, false) }
        return (height, height < (levels.last ?? height) - 0.5)
    }

    private func drawRoute(_ frame: DriveEngine.Frame, rig: CameraRig, style: CarStyle) throws {
        // Sous la voiture, une petite ligne à part prend le relais : elle ne se voit pas à travers la carrosserie.
        let halfCar = style.model.length / 2 * Self.magnification(at: Double(map.cameraState.zoom)) * rig.carPresence
        let reach = Self.trailLength * Self.magnification(at: Double(map.cameraState.zoom)) / Self.carMagnification
        guard let path else {
            let line = freeTrail.line(to: plane.point(frame.car.coordinate), gap: halfCar * 0.8, length: reach)
            return drawLine(ID.trail, line?.points ?? [], from: line?.from ?? 0, to: line?.to ?? 0)
        }
        let front = min((frame.distance + halfCar * 1.25) / path.length, 1)
        let back = max((frame.distance - halfCar * 0.8) / path.length, 0)
        try map.setLayerProperty(for: ID.routeLine, property: "line-trim-offset", value: [0, front])

        drawLine(ID.underCar, from: back * path.length, to: front * path.length)
        drawLine(ID.trail, from: back * path.length - reach, to: back * path.length)

        let ahead = arrows.filter { $0.start > frame.distance }
        if drawnArrows != ahead.count {
            drawnArrows = ahead.count
            map.updateGeoJSONSource(withId: ID.arrows, geoJSON: .featureCollection(FeatureCollection(features: ahead.map {
                var feature = Feature(geometry: .polygon(Polygon([$0.outline])))
                feature.properties = ["height": .number(heights.height(at: $0.start + 20) + Self.clearance + 0.3)]
                return feature
            })))
        }

        // Pas de bulle quand on reste sur la même rue : son nom est déjà sous la voiture.
        let turns = zip(path.steps, path.steps.dropFirst()).filter { previous, step in
            step.distance > frame.distance && step.turn != .straight && step.turn != .arrival && step.label != previous.street
        }.map(\.1)
        if drawnTurns != turns.count {
            drawnTurns = turns.count
            // Seulement les deux prochains virages, pour ne pas charger la carte.
            map.updateGeoJSONSource(withId: ID.turns, geoJSON: .featureCollection(FeatureCollection(features: turns.prefix(2).map { step in
                var feature = Feature(geometry: .point(Point(plane.coordinate(path.point(at: step.distance)))))
                feature.properties = ["image": .string(register("turn-\(step.label)") { MapBadges.turn(step.label, theme) })]
                return feature
            })))
        }
    }

    /// Morceau d'itinéraire redessiné à chaque image.
    private func drawLine(_ source: String, from start: Double, to end: Double) {
        guard let path else { return }
        let a = max(start, 0), b = min(end, path.length)
        let count = max(Int((b - a) / 2), 6)
        let points = b - a > 0.5 ? (0...count).map { path.point(at: a + (b - a) * Double($0) / Double(count)) } : []
        drawLine(source, points, from: heights.height(at: a), to: heights.height(at: b))
    }

    private func drawLine(_ source: String, _ points: [PlanePoint], from: Double, to: Double) {
        guard points.count > 1 else {
            map.updateGeoJSONSource(withId: source, geoJSON: .featureCollection(FeatureCollection(features: [])))
            return
        }
        var feature = Feature(geometry: .lineString(LineString(points.map(plane.coordinate))))
        feature.properties = ["from": .number(from + Self.clearance), "to": .number(to + Self.clearance)]
        map.updateGeoJSONSource(withId: source, geoJSON: .feature(feature))
    }

    /// De loin, la voiture laisse sa place au point bleu.
    private static func fading(far: Double, near: Double) -> [Any] { ["interpolate", ["linear"], ["zoom"], 12.8, far, 13.8, near] }

    /// Passage entre la carte à plat et la 3D.
    private func drawBlend(_ rig: CameraRig) throws {
        drawnBlend = rig.blend
        try map.setLayerProperty(for: ID.buildings, property: "fill-extrusion-vertical-scale", value: rig.buildingRise)
        try map.setLayerProperty(for: ID.buildings, property: "fill-extrusion-opacity", value: rig.buildingOpacity)
        try ground?.draw(rise: rig.buildingRise, presence: presence)
        try city?.draw(rise: rig.buildingRise, opacity: rig.buildingOpacity * presence, hasFacades: detail.hasFacades)
        try map.setLayerProperty(for: ID.carLayer, property: "model-opacity", value: Self.fading(far: 0, near: rig.carPresence))
        try map.setLayerProperty(for: ID.carGhost, property: "model-opacity", value: Self.fading(far: 0, near: Self.hiddenCarOpacity * rig.carPresence))
        try map.setLayerProperty(for: ID.puckLayer, property: "icon-opacity", value: Self.fading(far: 1, near: 1 - rig.carPresence))
        try map.setLayerProperty(for: ID.streetLayer, property: "icon-opacity", value: Self.fading(far: 0, near: rig.carPresence))
        let color = theme.routeFlat.mixed(with: theme.route, rig.carPresence)
        try map.setLayerProperty(for: ID.routeLine, property: "line-color", value: StyleColor(color).rawValue)
    }

    /// Nom à chercher dans la carte, qui abrège : « Seneca St », « W 33rd St », « Rte des Crêtes ».
    /// « Avenue de la Grande Armée » y devient « Av. de la Grande Armée » : on compare sans le premier mot.
    static func mapName(of street: String) -> String {
        let kind = ["Avenue ", "Boulevard "].first(where: street.hasPrefix) ?? ""
        return [(" Street", " St"), (" Avenue", " Ave"), ("Route ", "Rte "), ("West ", "W "), ("East ", "E "), ("North ", "N "), ("South ", "S ")]
            .reduce(String(street.dropFirst(kind.count))) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
    }

    /// Rues proches de la voiture, sauf celle où l'on roule, déjà nommée sous la voiture.
    static func sideStreets(except street: String) -> Exp {
        let short = mapName(of: street)
        return Exp(.all) {
            Exp(.has) { "name" }
            Exp(.match) { Exp(.get) { "class" }; ["primary", "secondary", "tertiary", "street"]; true; false }
            Exp(.lt) { Exp(.distanceFromCenter); 0.9 }
            Exp(.gt) { Exp(.abs) { Exp(.distanceFromCenter) }; 0.08 } // jamais à moitié caché derrière la voiture
            Exp(.not) { Exp(.inExpression) { short.isEmpty ? "?" : short; Exp(.get) { "name" } } }
        }
    }

    /// La carte vient de recevoir un morceau de rue ou de ville.
    func streetsDidLoad(_ tile: CanonicalTileID?) {
        // Donner une hauteur à un immeuble fait aussi annoncer son carré. Pendant l'ouverture, toute la ville serait relue plusieurs fois pour rien.
        if !isReady, let tile, !seenTiles.insert("\(tile.z)/\(tile.x)/\(tile.y)").inserted { return }
        city?.dataDidLoad()
        ground?.dataDidLoad()
        streets?.dataDidLoad()
        roads?.dataDidLoad()
        readAgainSoon()
    }

    /// À l'arrêt, plus aucune image ne relance la lecture : sans cela, un parc lu trop tôt resterait sans haies ni bancs.
    private func readAgainSoon(after delay: Double = 4.5) {
        guard retry == nil else { return }
        retry = Task { [weak self] in
            // Un peu plus que le repos entre deux lectures du sol et des rues.
            try? await Task.sleep(for: .seconds(self?.isReady == false ? 0.3 : delay))
            guard let self, !Task.isCancelled else { return }
            retry = nil
            ground?.update(isReady: city?.isSettled ?? true) { [city] in city?.drawn ?? [] }
            streets?.update { [city] in city?.buildings ?? [] }
            keepReading()
        }
    }

    /// Les jardins attendent que tous les bâtiments soient lus : sur un téléphone occupé, cela peut prendre plusieurs essais.
    private func keepReading() {
        if ground?.isWaiting == true || !isReady { readAgainSoon(after: 1.5) }
    }

    #if DEBUG
    func check(with audit: CityAudit) async {
        if let city { await audit.watch(map, city: city) }
    }
    #endif

    // MARK: Hauteur des routes

    /// À l'arrêt, plus aucune image ne relance la lecture : on la refait quand les routes sont chargées.
    func mapDidLoad() {
        lastOrderCheck = .distantPast
        keepLayerOrder()
        ground?.update(isReady: city?.isSettled ?? true) { [city] in city?.drawn ?? [] }
        city?.lookAround()
        if presence == 1 { city?.checkFacades() }
        streets?.update { [city] in city?.buildings ?? [] }
        keepReading()
        // Carte libre : on lit déjà tout ce qu'il faut autour de la voiture, inutile de ralentir les gestes.
        guard let drawnDistance, last?.rig.isFollowing == true else { return }
        lastHeightQuery = .distantPast
        readHeights(around: drawnDistance)
    }

    /// Lit la hauteur des routes affichées, une fois par seconde au plus.
    private func readHeights(around distance: Double) {
        guard Date().timeIntervalSince(lastHeightQuery) > 1, map.sourceExists(withId: ID.detailedRoads) else { return }
        lastHeightQuery = Date()
        lastHeightDistance = distance
        let options = SourceQueryOptions(sourceLayerIds: ["hd_road_polygon", "hd_road_elevation"] + (path == nil ? ["hd_road_line"] : []), filter: ["all"])
        map.querySourceFeatures(for: ID.detailedRoads, options: options) { [weak self] result in
            guard let self, case .success(let found) = result, !found.isEmpty else { return }
            let features = found.map(\.queriedFeature.feature), plane = plane, known = heights
            guard let path else {
                Task { [weak self] in
                    let (surfaces, lanes) = await Task.detached(priority: .userInitiated) {
                        (RoadSurfaces(features: features, plane: plane), LaneMap(features: features, plane: plane))
                    }.value
                    self?.surfaces = surfaces
                    self?.controller?.use(lanes)
                    self?.heightsVersion += 1
                    self?.redraw()
                }
                return
            }
            // Hors du fil d'affichage : ce calcul dure plus longtemps qu'une image.
            Task { [weak self] in
                let heights = await Task.detached(priority: .userInitiated) {
                    var heights = known
                    heights.update(from: distance - 60, to: distance + 500, path: path,
                                   surfaces: RoadSurfaces(features: features, plane: plane))
                    return heights
                }.value
                guard let self else { return }
                self.heights = heights
                heightsVersion += 1
                attempt { try self.drawHeights(around: distance) }
            }
        }
    }

    private func drawHeights(around distance: Double) throws {
        guard let path else { return }
        let profile = heights.profile(from: distance - 120, to: min(distance + 500, path.length))
        let stops = profile.flatMap { [min($0.distance / path.length, 1), $0.height + Self.clearance] }
        guard stops != drawnProfile else { return }
        drawnProfile = stops
        let offset: [Any] = ["interpolate", ["linear"], ["line-progress"]] + stops
        try map.setLayerProperty(for: ID.routeLine, property: "line-z-offset", value: offset)
        drawnArrows = nil
        redraw()
        // Mapbox place la voiture en douceur : à l'arrêt, il faut encore quelques images pour qu'elle arrive.
        settling?.cancel()
        settling = Task { [weak self] in
            for step in 1...8 {
                try? await Task.sleep(for: .milliseconds(80))
                guard let self, !Task.isCancelled else { return }
                nudge = step.isMultiple(of: 2) ? 0 : 1e-3
                redraw()
            }
        }
    }

    /// Redessine la voiture et la ligne telles qu'elles sont maintenant, sans jamais toucher à la caméra.
    private func redraw() {
        guard let last else { return }
        draw(last.frame, rig: last.rig, style: last.style)
    }

    // MARK: Outils

    /// Ajoute l'image à la carte la première fois qu'on en a besoin, et renvoie son nom.
    private func register(_ name: String, _ make: () -> UIImage) -> String {
        if registeredImages.insert(name).inserted {
            attempt { try map.addImage(make(), id: name) }
        }
        return name
    }

    private func attempt(_ work: () throws -> Void) {
        do { try work() } catch { assertionFailure("Carte non mise à jour : \(error)") }
    }
}

private extension LaneMap {
    init(features: [Feature], plane: LocalPlane) {
        self.init()
        for feature in features {
            func text(_ key: String) -> String { if case .string(let value)?? = feature.properties?[key] { value } else { "" } }
            // Au niveau du sol seulement : les bandes d'un pont se mélangeraient à celles de la rue du dessous.
            if case .number(let level)?? = feature.properties?["level"], level != 0 { continue }
            switch feature.geometry {
            case .lineString(let line) where ["lanes", "edge"].contains(text("class")):
                lines.append(line.coordinates.map(plane.point))
            case .multiLineString(let group) where ["lanes", "edge"].contains(text("class")):
                lines += group.coordinates.map { $0.map(plane.point) }
            case .polygon(let polygon) where text("class") == "road":
                surfaces += polygon.coordinates.prefix(1).map { $0.map(plane.point) }
            case .multiPolygon(let group) where text("class") == "road":
                surfaces += group.polygons.compactMap { $0.coordinates.first?.map(plane.point) }
            default: continue
            }
        }
    }
}

private extension RoadSurfaces {
    init(features: [Feature], plane: LocalPlane) {
        self.init()
        for feature in features {
            guard let properties = feature.properties else { continue }
            let curve = Self.number(properties["3d_elevation_id"]).map { Int($0) }
            switch feature.geometry {
            case .point(let point):
                guard let curve, let height = Self.height(properties["height"]),
                      let index = Self.number(properties["elevation_idx"]).map({ Int($0) }),
                      curves[curve]?.points.contains(where: { $0.index == index }) != true else { continue }
                curves[curve, default: Curve()].points.append((index, plane.point(point.coordinates), height))
            case .polygon(let polygon):
                add(polygon, properties, curve, plane)
            case .multiPolygon(let group):
                for polygon in group.polygons { add(polygon, properties, curve, plane) }
            default:
                continue
            }
        }
        for id in curves.keys { curves[id]?.points.sort { $0.index < $1.index } }
    }

    private mutating func add(_ polygon: Polygon, _ properties: JSONObject, _ curve: Int?, _ plane: LocalPlane) {
        if case .string("curve_meta")? = properties["type"] ?? nil {
            if let curve, let height = Self.height(properties["fixed_height"]) { curves[curve, default: Curve()].fixedHeight = height }
        } else if case .string(let kind)? = properties["class"] ?? nil, kind == "road" || kind == "bridge" {
            surfaces.append(Surface(rings: polygon.coordinates.map { $0.map(plane.point) }, curve: curve))
        }
    }

    private static func number(_ value: JSONValue??) -> Double? {
        if case .number(let number)?? = value { return number }
        return nil
    }

    /// Hauteurs codées en dixièmes de millimètre ; les valeurs négatives arrivent sous forme d'entiers non signés.
    private static func height(_ value: JSONValue??) -> Double? {
        guard let raw = number(value) else { return nil }
        return (raw > 9e18 ? raw - 18_446_744_073_709_551_616 : raw) / 10_000
    }
}
