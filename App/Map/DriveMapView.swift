@_spi(Experimental) import MapboxMaps // pour les arêtes arrondies des immeubles
import SwiftUI

/// Contenu fixe de la carte. Ce qui bouge est dessiné par `MapScene`.
struct DriveMapView: View {
    let controller: DriveController
    let theme: MapTheme
    /// Le style est lu et la scène est prête à recevoir la ville.
    let onScene: (MapScene) -> Void
    @State private var stage = Stage()

    private typealias ID = MapScene.ID

    /// La carte garde ses réactions, qui gardent la scène, qui garde la carte : sans couper ce cercle,
    /// chaque carte quittée resterait en mémoire (environ 300 Mo).
    @MainActor private final class Stage {
        var scene: MapScene?
    }

    var body: some View {
        GeometryReader { geometry in
            MapReader { proxy in
                Map(initialViewport: opening) {
                    if controller.trip == .demo(.mountain) {
                        Self.relief
                        // Le relief de Mapbox monte par paliers : de près, il découpe les routes en dents de scie.
                        // On le garde pour les vues d'ensemble, et on dessine ses ombres au sol pour la conduite.
                        Terrain(sourceId: "relief").exaggeration(Exp(.interpolate) {
                            Exp(.linear); Exp(.zoom); 12; 1; 13.7; 0
                        })
                        HillshadeLayer(id: "relief-shading", source: "relief")
                            .hillshadeExaggeration(0.9)
                            .hillshadeShadowColor(theme.hillShadow)
                            .hillshadeHighlightColor(theme.hillLight)
                            .hillshadeAccentColor(theme.hillAccent)
                            .hillshadeEmissiveStrength(0.6)
                            .slot(.bottom)
                    }
                    lights
                    detailedRoads
                    buildings
                    trees
                    routeLines
                    signs
                    car
                }
                .mapStyle(theme.style(detailedRoads: true))
                // `MapTouches` est seul à bouger la caméra : deux systèmes à la fois la feraient sauter.
                .gestureOptions(GestureOptions(panEnabled: false, pinchEnabled: false, rotateEnabled: false,
                                               pitchEnabled: false, doubleTapToZoomInEnabled: false,
                                               doubleTouchToZoomOutEnabled: false, quickZoomEnabled: false))
                .ornamentOptions(OrnamentOptions(scaleBar: .init(visibility: .hidden),
                                                 compass: .init(visibility: .hidden),
                                                 logo: .init(margins: CGPoint(x: 16, y: 6)),
                                                 attributionButton: .init(margins: CGPoint(x: 10, y: 0))))
                .onMapIdle { _ in stage.scene?.mapDidLoad() }
                .onSourceDataLoaded { event in
                    if event.sourceId == "streets", event.type == .tile { stage.scene?.streetsDidLoad(event.tileId) }
                }
                .onStyleLoaded { _ in
                    guard let map = proxy.map else { return }
                    let scene = MapScene(map: map, controller: controller, theme: theme, size: geometry.size)
                    stage.scene = scene
                    onScene(scene)
                    #if DEBUG
                    if UserDefaults.standard.bool(forKey: "controle") {
                        Task { [weak scene] in await scene?.check(with: controller.audit) }
                    }
                    #endif
                }
            }
        }
        .ignoresSafeArea()
        .onDisappear { stage.scene = nil }
        .onChange(of: Appearance.shared.detail) { _, detail in stage.scene?.show(detail) }
    }

    /// Une carte qui en remplace une autre s'ouvre au même endroit.
    private var opening: Viewport {
        let view = controller.scene?.currentView
        return .camera(center: view?.center ?? controller.start.car.coordinate,
                       zoom: view?.zoom ?? CameraRig.driveZoom,
                       bearing: view?.bearing ?? controller.start.cameraBearing,
                       pitch: view?.pitch ?? CameraRig.drivePitch)
    }

    // MARK: Décor

    private static let relief: RasterDemSource = {
        var source = RasterDemSource(id: "relief")
        source.url = "mapbox://mapbox.mapbox-terrain-dem-v1"
        source.tileSize = 514
        source.maxzoom = 14
        return source
    }()

    /// Lumière douce et bleutée, sans reflets : tout paraît mat, comme une maquette.
    @MapContentBuilder private var lights: some MapContent {
        AmbientLight(id: "ambient")
            .color(theme.ambient)
            .intensity(theme.ambientStrength)
        DirectionalLight(id: "sun")
            .color(theme.sun)
            .intensity(theme.sunStrength)
            .direction(azimuthal: 215, polar: theme.sunTilt)
            .castShadows(true)
            .shadowIntensity(theme.shadow)
        Atmosphere()
            .range(start: 0.8, end: 6)
            .color(theme.fog)
            .highColor(theme.fog)
            .spaceColor(theme.fog)
            .horizonBlend(0.1)
            .starIntensity(0)
    }

    static func simpleHeight(hasFacades: Bool) -> Exp {
        hasFacades ? Exp(.step) { Exp(.zoom); height("main"); CityScene.minimumZoom; height("low") } : height("main")
    }

    /// Hauteur des volumes simples : celle du relevé (voir `MeasuredLevels`) quand il existe, sinon celle de la carte.
    private static func height(_ measured: String) -> Exp {
        Exp(.max) {
            Exp(.min) {
                Exp(.sum) { Exp(.number) { Exp(.get) { "min_height" }; 0 }; 0.5 }
                Exp(.number) { Exp(.featureState) { measured }; 1000 }
            }
            Exp(.subtract) { Exp(.product) { Exp(.number) { Exp(.featureState) { measured }; Exp(.get) { "height" }; 0 }; 0.98 }; 0.5 }
        }
    }

    @MapContentBuilder private var buildings: some MapContent {
        VectorSource(id: "streets").url("mapbox://mapbox.mapbox-streets-v8")
        // Empreinte visible à plat, d'où l'immeuble sort en 3D.
        FillLayer(id: "building-footprints", source: "streets")
            .sourceLayer("building")
            .minZoom(14)
            .fillColor(theme.plaza)
            .fillEmissiveStrength(0.6)
            .slot(.bottom)
        FillExtrusionLayer(id: ID.buildings, source: "streets")
            .sourceLayer("building")
            .minZoom(14)
            .filter(Exp(.all) {
                Exp(.eq) { Exp(.get) { "extrude" }; "true" }
                Exp(.eq) { Exp(.get) { "underground" }; "false" }
            })
            .fillExtrusionColor(buildingColor)
            // Toujours présent, derrière la façade que pose `CityScene` : un immeuble n'est ainsi jamais absent.
            // Mapbox dessine les deux avec un petit écart : un peu plus bas et reculé, le volume ne passe jamais devant.
            // Sans façades, de loin, il se montre seul : il prend alors la hauteur du corps principal.
            .fillExtrusionHeight(Self.simpleHeight(hasFacades: true))
            .fillExtrusionTranslateAnchor(.viewport)
            .fillExtrusionTranslate(Self.setBack)
            .fillExtrusionBase(Exp(.number) { Exp(.get) { "min_height" }; 0 })
            .fillExtrusionVerticalGradient(true)
            .fillExtrusionEdgeRadius(0.3)
            .fillExtrusionAmbientOcclusionIntensity(0.35)
            .fillExtrusionAmbientOcclusionRadius(4)
            .slot(.middle)
    }

    /// Routes détaillées, lues pour connaître la hauteur des ponts.
    @MapContentBuilder private var detailedRoads: some MapContent {
        VectorSource(id: ID.detailedRoads).url("mapbox://mapbox.hd-road-v1-bounded")
        // Une source ne charge que si une couche l'utilise ; celle-ci reste invisible.
        LineLayer(id: "detailed-roads-loader", source: ID.detailedRoads)
            .sourceLayer("hd_road_line")
            .minZoom(16)
            .lineOpacity(0)
    }

    /// Sans la seconde langue, comme `StreetName.short`.
    private static let shortName = Exp(.switchCase) {
        Exp(.inExpression) { " – "; Exp(.get) { "name" } }
        Exp(.slice) { Exp(.get) { "name" }; 0; Exp(.indexOf) { " – "; Exp(.get) { "name" } } }
        Exp(.get) { "name" }
    }

    /// Ce qui change à chaque image est découpé en grands carrés, précis à 6 cm : plus fins, il y en aurait des dizaines à refaire.
    private static let liveZoom = 16.0

    /// Ligne redessinée en roulant ; `lineMetrics` permet d'y faire varier couleur et hauteur.
    private static func liveLine(_ id: String) -> GeoJSONSource {
        var source = GeoJSONSource(id: id)
        source.data = .featureCollection(FeatureCollection(features: []))
        source.lineMetrics = true
        source.tolerance = 0
        source.maxzoom = liveZoom
        return source
    }

    /// Hauteur entre les deux bouts d'un petit morceau de ligne.
    private static let slope = Exp(.interpolate) {
        Exp(.linear)
        Exp(.lineProgress)
        0
        Exp(.get) { "from" }
        1
        Exp(.get) { "to" }
    }

    /// Mêmes emplacements que les arbres de Mapbox, avec nos propres formes.
    @MapContentBuilder private var trees: some MapContent {
        VectorSource(id: "trees").url("mapbox://mapbox.mapbox-models-v1")
        ForEvery(["tree-leafy", "tree-poplar", "tree-pine", "tree-blossom"], id: \.self) { name in
            if let url = ModelPaint.url(name, theme) {
                Model(id: name, uri: url)
            }
        }
        ModelLayer(id: ID.trees, source: "trees")
            .sourceLayer("tree")
            .minZoom(15)
            .modelId("tree-leafy") // Formes, tailles et orientations variées par `CityScene`.
            .modelOpacity(Exp(.interpolate) { Exp(.linear); Exp(.zoom); 15; 0; 16; 1 })
            .modelCastShadows(true)
            .slot(.middle)
    }

    /// Un mètre vers le fond de l'écran, quel que soit le zoom.
    private static let setBack = Exp(.interpolate) {
        Exp(.exponential) { 2 }
        Exp(.zoom)
        14
        [0.0, -0.32]
        20
        [0.0, -20.0]
    }

    /// Une teinte par immeuble, toujours la même pour un immeuble donné.
    private var buildingColor: Exp {
        Exp(.match) {
            Exp(.mod) { Exp(.toNumber) { Exp(.id) }; 4 }
            0
            theme.volumes[0]
            1
            theme.volumes[1]
            2
            theme.volumes[2]
            theme.volumes[3]
        }
    }

    // MARK: Itinéraire

    @MapContentBuilder private var routeLines: some MapContent {
        routeSource
        // Le chemin parcouru s'efface peu à peu derrière la voiture.
        Self.liveLine(ID.trail)
        LineLayer(id: "trail-line", source: ID.trail)
            .lineGradient(Exp(.interpolate) {
                Exp(.linear); Exp(.lineProgress)
                0
                theme.travelled.withAlphaComponent(0)
                0.8
                theme.travelled
            })
            .lineWidth(Self.roadWidth(0.9))
            .lineJoin(.miter)
            .lineEmissiveStrength(0.8)
            .lineOcclusionOpacity(0.45)
            .lineElevationReference(.ground)
            .lineZOffset(Self.slope)
            .slot(.middle)
        // Sous la voiture, qui cache le passage du bleu au gris. Pas de partie translucide ici :
        // la ligne se verrait à travers la carrosserie.
        Self.liveLine(ID.underCar)
        LineLayer(id: "under-car-line", source: ID.underCar)
            .lineGradient(Exp(.interpolate) {
                Exp(.linear); Exp(.lineProgress)
                0.35
                theme.travelled
                0.6
                theme.route
            })
            .lineBorderGradient(Exp(.interpolate) {
                Exp(.linear); Exp(.lineProgress)
                0.35
                theme.travelled
                0.6
                theme.routeEdge
            })
            .lineBorderWidth(1.6)
            .lineWidth(Self.roadWidth(1))
            .lineJoin(.miter)
            .lineEmissiveStrength(1)
            .lineOcclusionOpacity(0)
            .lineElevationReference(.ground)
            .lineZOffset(Self.slope)
            .slot(.middle)
        LineLayer(id: ID.routeLine, source: ID.route)
            .lineColor(theme.route)
            .lineWidth(Self.roadWidth(1))
            .lineBorderColor(theme.routeEdge)
            .lineBorderWidth(1.6)
            .lineJoin(.miter) // une jointure ronde se superpose et raie les parties translucides
            .lineEmissiveStrength(1)
            .lineOcclusionOpacity(0.55)
            .lineElevationReference(.ground)
            .slot(.middle)

        GeoJSONSource(id: ID.arrows).data(.featureCollection(FeatureCollection(features: [])))
        FillLayer(id: "arrow-fill", source: ID.arrows)
            .fillColor(.white)
            .fillZOffset(Exp(.get) { "height" })
            .fillEmissiveStrength(1)
            .minZoom(15.5)
            .slot(.middle)
        LineLayer(id: "arrow-edge", source: ID.arrows)
            .lineColor(theme.routeEdge)
            .lineWidth(2)
            .lineJoin(.round)
            .lineEmissiveStrength(1)
            .lineOcclusionOpacity(0.4)
            .lineElevationReference(.ground)
            .lineZOffset(Exp(.get) { "height" })
            .minZoom(15.5)
            .slot(.middle)
    }

    private var routeSource: GeoJSONSource {
        var source = GeoJSONSource(id: ID.route)
        source.data = controller.path.map { .geometry(.lineString(LineString($0.coordinates))) } ?? .featureCollection(FeatureCollection(features: []))
        source.lineMetrics = true // nécessaire pour séparer le trajet parcouru du trajet restant
        return source
    }

    /// Environ une voie de large de près, sans devenir un fil quand on recule.
    private static func roadWidth(_ factor: Double) -> Exp {
        Exp(.interpolate) {
            Exp(.exponential) { 2 }
            Exp(.zoom)
            13
            4.5 * factor
            16
            7.0 * factor
            18
            17.0 * factor
            21
            130.0 * factor
        }
    }

    // MARK: Voiture

    private var positionSource: GeoJSONSource {
        var source = GeoJSONSource(id: ID.position)
        source.data = .feature(Feature(geometry: .point(Point(controller.start.car.coordinate))))
        source.maxzoom = Self.liveZoom
        return source
    }

    @MapContentBuilder private var car: some MapContent {
        positionSource
        SymbolLayer(id: ID.glowLayer, source: ID.position)
            .iconImage("glow")
            .iconPitchAlignment(.map)
            .iconAllowOverlap(true)
            .iconIgnorePlacement(true)
            .iconEmissiveStrength(1)
            .iconOpacity(Exp(.interpolate) { Exp(.linear); Exp(.zoom); 12.8; 0; 13.8; Exp(.get) { "glow" } })
            .symbolZOffset(Exp(.get) { "height" })
            .slot(.middle)
        if let url = controller.style.model.url {
            let start = controller.start.car
            ModelSource(id: ID.car).models([
                Model(id: ID.carModel, uri: url,
                      position: [start.coordinate.longitude, start.coordinate.latitude],
                      orientation: [0, 0, start.bearing + 180])
            ])
            // La voiture pleine est cachée par ce qui passe devant elle : pont ou immeuble.
            ModelLayer(id: ID.carLayer, source: ID.car)
                .modelType(.common3d)
                .modelScale(Self.carScale)
                .modelEmissiveStrength(0.35)
            // Sa copie translucide se dessine par-dessus tout : on devine la partie cachée.
            ModelLayer(id: ID.carGhost, source: ID.car)
                .modelType(.locationIndicator)
                .modelScale(Self.carScale)
                .modelEmissiveStrength(0.35)
                .modelOpacity(MapScene.hiddenCarOpacity)
        }
        SymbolLayer(id: ID.puckLayer, source: ID.position)
            .iconImage("puck")
            .iconSize(Exp(.interpolate) { Exp(.linear); Exp(.zoom); 6; 0.5; 13; 0.75; 15; 1 })
            .iconRotate(Exp(.get) { "bearing" })
            .iconRotationAlignment(.map)
            .iconPitchAlignment(.map)
            .iconAllowOverlap(true)
            .iconIgnorePlacement(true)
            .iconEmissiveStrength(1)
        SymbolLayer(id: ID.streetLayer, source: ID.position)
            .iconImage(Exp(.image) { Exp(.get) { "street" } })
            .iconAnchor(.top)
            .iconOffset(x: 0, y: 30)
            .symbolZOffset(Exp(.get) { "height" })
            .iconAllowOverlap(true)
            .iconIgnorePlacement(true)
            .iconEmissiveStrength(1)
    }

    /// Plus grande que nature pour rester lisible, comme dans la vidéo ; taille constante à l'écran en reculant.
    static let carScale = Exp(.interpolate) {
        Exp(.exponential) { 0.5 }
        Exp(.zoom)
        14.0
        [60.8, 60.8, 60.8]
        18.0
        [3.8, 3.8, 3.8]
        20.0
        [1.9, 1.9, 1.9]
    }

    // MARK: Panneaux

    @MapContentBuilder private var signs: some MapContent {
        StyleImage(id: "glow", image: MapBadges.glow(theme))
        StyleImage(id: "puck", image: MapBadges.puck(theme))
        StyleImage(id: "signal", image: MapBadges.signal)
        StyleImage(id: "speed-camera", image: MapBadges.speedCamera)
        StyleImage(id: "park", image: MapBadges.park(theme))
        StyleImage(id: "side-street", image: MapBadges.sideStreet(theme))
        StyleImage(id: "destination", image: MapBadges.destination)
        ForEvery(MapPlace.allCases, id: \.self) { place in
            StyleImage(id: place.image, image: MapBadges.place(place, theme))
        }

        placeLayer("places", from: "poi_label", minZoom: 15)
            .filter(Exp(.all) {
                Exp(.match) { Exp(.get) { "maki" }; MapPlace.allCases.flatMap(\.kinds); true; false }
                // Musées et monuments : les plus connus seulement, sinon chaque statue aurait son étoile.
                Exp(.any) {
                    Exp(.match) { Exp(.get) { "maki" }; MapPlace.museum.kinds + MapPlace.monument.kinds; false; true }
                    Exp(.lte) { Exp(.get) { "filterrank" }; 2 }
                }
                Self.awayFromCar
            })
            .iconImage(Self.placeImage)
        // Les arrêts de bus et de tram, trop nombreux, ne sont pas montrés.
        placeLayer("stations", from: "transit_stop_label", minZoom: 13)
            .filter(Exp(.all) {
                Exp(.match) { Exp(.get) { "mode" }; ["rail", "metro_rail"]; true; false }
                Exp(.match) { Exp(.get) { "stop_type" }; ["station", "stop"]; true; false }
                Self.awayFromCar
            })
            .iconImage(MapPlace.station.image)

        SymbolLayer(id: "parks", source: "streets")
            .sourceLayer("poi_label")
            .minZoom(14.5)
            .filter(Exp(.eq) { Exp(.get) { "maki" }; "park" })
            .iconImage("park")
            .textField(Exp(.get) { "name" })
            .textFont(["DIN Pro Medium", "Arial Unicode MS Regular"])
            .textSize(14)
            .textMaxWidth(8)
            .textAnchor(.top)
            .textOffset(x: 0, y: 1)
            .textColor(theme.parkText)
            .textHaloColor(theme.ground)
            .textHaloWidth(1.4)
            .textEmissiveStrength(1)
            .iconEmissiveStrength(1)

        SymbolLayer(id: ID.sideStreets, source: "streets")
            .sourceLayer("road")
            .minZoom(17)
            .filter(MapScene.sideStreets(except: ""))
            .symbolPlacement(.lineCenter)
            .iconImage("side-street")
            .iconTextFit(.both)
            .iconTextFitPadding(UIEdgeInsets(top: 3, left: 6, bottom: 3, right: 6))
            .iconRotationAlignment(.viewport)
            .iconPitchAlignment(.viewport)
            .textField(Self.shortName)
            .textFont(["DIN Pro Medium", "Arial Unicode MS Regular"])
            .textSize(12)
            .textRotationAlignment(.viewport)
            .textPitchAlignment(.viewport)
            .textPadding(80)
            .textColor(theme.sideStreetText)
            .textEmissiveStrength(1)
            .iconEmissiveStrength(1)

        points("signals", controller.path?.signals ?? [], image: "signal", minZoom: 15.5, overlap: false)
        points("cameras", controller.path?.cameras ?? [], image: "speed-camera", minZoom: 13)
        points("end", controller.path?.coordinates.suffix(1) ?? [], image: "destination", minZoom: 9)

        GeoJSONSource(id: ID.turns).data(.featureCollection(FeatureCollection(features: [])))
        SymbolLayer(id: "turn-bubbles", source: ID.turns)
            .minZoom(13.5)
            .iconImage(Exp(.image) { Exp(.get) { "image" } })
            .iconAnchor(.bottomLeft)
            .iconOffset(x: 6, y: -4)
            .iconAllowOverlap(true)
            .iconEmissiveStrength(1)
    }

    private static let placeImage = Exp(.match) {
        Exp(.get) { "maki" }
        MapPlace.fuel.kinds; MapPlace.fuel.image
        MapPlace.charging.kinds; MapPlace.charging.image
        MapPlace.parking.kinds; MapPlace.parking.image
        MapPlace.hospital.kinds; MapPlace.hospital.image
        MapPlace.museum.kinds; MapPlace.museum.image
        MapPlace.monument.image
    }

    /// La voiture est au centre de la carte : un nom à cet endroit passerait dessous.
    private static let awayFromCar = Exp(.gt) { Exp(.abs) { Exp(.distanceFromCenter) }; 0.1 }

    /// Icône et nom d'un repère : ensemble, ou pas du tout.
    private func placeLayer(_ id: String, from sourceLayer: String, minZoom: Double) -> SymbolLayer {
        SymbolLayer(id: id, source: "streets")
            .sourceLayer(sourceLayer)
            .minZoom(minZoom)
            .iconPadding(14)
            .textField(Self.shortName)
            .textFont(["DIN Pro Medium", "Arial Unicode MS Regular"])
            .textSize(12)
            .textMaxWidth(8)
            .textAnchor(.top)
            .textOffset(x: 0, y: 1)
            .textColor(theme.placeText)
            .textHaloColor(theme.ground)
            .textHaloWidth(1.4)
            .textEmissiveStrength(1)
            .iconEmissiveStrength(1)
    }

    @MapContentBuilder
    private func points(_ id: String, _ coordinates: some Sequence<CLLocationCoordinate2D>,
                        image: String, minZoom: Double, overlap: Bool = true) -> some MapContent {
        GeoJSONSource(id: id).data(.featureCollection(FeatureCollection(features: coordinates.map {
            Feature(geometry: .point(Point($0)))
        })))
        SymbolLayer(id: "\(id)-icons", source: id)
            .iconImage(image)
            .iconAnchor(.bottom)
            .iconAllowOverlap(overlap)
            .iconEmissiveStrength(1)
            .minZoom(minZoom)
    }
}
