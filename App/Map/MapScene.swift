@_spi(Experimental) import MapboxMaps // pour la table de couleurs
import UIKit

/// Dessine sur la carte tout ce qui bouge : voiture, itinéraire restant, étiquettes et caméra.
@MainActor
final class MapScene {
    enum ID {
        static let route = "route", routeLine = "route-line", travelledLine = "route-travelled"
        static let car = "car", carLayer = "car-layer", carModel = "car-model"
        static let position = "position", puckLayer = "puck", glowLayer = "car-glow", streetLayer = "current-street"
        static let arrows = "arrows", turns = "turns"
        static let buildings = "buildings", sideStreets = "side-streets"
    }

    static let carURL = Bundle.main.url(forResource: "car-white", withExtension: "glb")

    private let map: MapboxMap
    private let path: RoutePath
    private let arrows: [TurnArrow]
    private let padding: UIEdgeInsets
    private var drawnBlend: Double?
    private var drawnArrows: Int?
    private var drawnTurns: Int?
    private var drawnStreet: String?
    private var registeredImages: Set<String> = []

    init(map: MapboxMap, controller: DriveController, size: CGSize) {
        self.map = map
        path = controller.path
        arrows = controller.arrows
        // Voiture au tiers bas de l'écran : on voit loin devant.
        padding = UIEdgeInsets(top: size.height * 0.36, left: 0, bottom: 0, right: 0)
        attempt { try map.setStyleImportColorTheme(importId: "basemap", colorTheme: ColorTheme(uiimage: MapPalette.table)) }
    }

    var currentView: CameraRig.View {
        let state = map.cameraState
        return .init(center: state.center, zoom: state.zoom, bearing: state.bearing, pitch: state.pitch)
    }

    func draw(_ frame: DriveEngine.Frame, rig: CameraRig) {
        attempt {
            try drawCar(frame)
            try drawRoute(frame)
            if drawnBlend != rig.blend { try drawBlend(rig) }
        }
        guard rig.isFollowing else { return }
        let view = rig.view(behind: frame.car.coordinate, bearing: frame.cameraBearing)
        map.setCamera(to: CameraOptions(center: view.center, padding: padding, zoom: view.zoom,
                                        bearing: view.bearing, pitch: view.pitch))
    }

    // MARK: Éléments

    static func model(for car: CarPose, tilt: Double = 0) -> [String: Any]? {
        guard let carURL else { return nil }
        // L'avant du modèle pointe à l'opposé du nord, d'où les 180°.
        return ["uri": carURL.absoluteString,
                "position": [car.coordinate.longitude, car.coordinate.latitude],
                "orientation": [0, tilt, car.bearing + 180]]
    }

    private func drawCar(_ frame: DriveEngine.Frame) throws {
        if let model = Self.model(for: frame.car, tilt: sideTilt(of: frame.car)) {
            try map.setSourceProperty(for: ID.car, property: "models", value: [ID.carModel: model])
        }
        let street = path.step(at: frame.distance)?.street ?? ""
        if drawnStreet != street {
            drawnStreet = street
            try map.updateLayer(withId: ID.sideStreets, type: SymbolLayer.self) { $0.filter = Self.sideStreets(except: street) }
        }
        var feature = Feature(geometry: .point(Point(frame.car.coordinate)))
        feature.properties = ["bearing": .number(frame.car.bearing),
                              "street": .string(street.isEmpty ? "" : register("street-\(street)") { MapBadges.street(street) })]
        map.updateGeoJSONSource(withId: ID.position, geoJSON: .feature(feature))
    }

    private func drawRoute(_ frame: DriveEngine.Frame) throws {
        let done = min(frame.distance / path.length, 1)
        try map.setLayerProperty(for: ID.routeLine, property: "line-trim-offset", value: [0, done])
        try map.setLayerProperty(for: ID.travelledLine, property: "line-trim-offset", value: [done, 1])

        let ahead = arrows.filter { $0.start > frame.distance }
        if drawnArrows != ahead.count {
            drawnArrows = ahead.count
            map.updateGeoJSONSource(withId: ID.arrows, geoJSON: .featureCollection(FeatureCollection(features: ahead.map {
                Feature(geometry: .polygon(Polygon([$0.outline])))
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
                var feature = Feature(geometry: .point(Point(path.plane.coordinate(path.point(at: step.distance)))))
                feature.properties = ["image": .string(register("turn-\(step.label)") { MapBadges.turn(step.label) })]
                return feature
            })))
        }
    }

    /// Passage entre la carte à plat et la 3D.
    private func drawBlend(_ rig: CameraRig) throws {
        drawnBlend = rig.blend
        try map.setLayerProperty(for: ID.buildings, property: "fill-extrusion-vertical-scale", value: rig.buildingRise)
        try map.setLayerProperty(for: ID.buildings, property: "fill-extrusion-opacity", value: rig.buildingOpacity)
        try map.setLayerProperty(for: ID.carLayer, property: "model-opacity", value: rig.carPresence)
        try map.setLayerProperty(for: ID.glowLayer, property: "circle-opacity", value: 0.55 * rig.carPresence)
        try map.setLayerProperty(for: ID.puckLayer, property: "icon-opacity", value: 1 - rig.carPresence)
        try map.setLayerProperty(for: ID.streetLayer, property: "icon-opacity", value: rig.carPresence)
        let color = MapTheme.routeFlat.mixed(with: MapTheme.route, rig.carPresence)
        try map.setLayerProperty(for: ID.routeLine, property: "line-color", value: StyleColor(color).rawValue)
    }

    /// Rues proches de la voiture, sauf celle où l'on roule, déjà nommée sous la voiture.
    static func sideStreets(except street: String) -> Exp {
        // La carte abrège les noms anglais : « Seneca St » pour « Seneca Street ».
        let short = street.replacingOccurrences(of: " Street", with: " St").replacingOccurrences(of: " Avenue", with: " Ave")
        return Exp(.all) {
            Exp(.has) { "name" }
            Exp(.match) { Exp(.get) { "class" }; ["primary", "secondary", "tertiary", "street"]; true; false }
            Exp(.lt) { Exp(.distanceFromCenter); 0.9 }
            Exp(.not) { Exp(.inExpression) { short.isEmpty ? "?" : short; Exp(.get) { "name" } } }
        }
    }

    // MARK: Outils

    /// Ajoute l'image à la carte la première fois qu'on en a besoin, et renvoie son nom.
    private func register(_ name: String, _ make: () -> UIImage) -> String {
        if registeredImages.insert(name).inserted {
            attempt { try map.addImage(make(), id: name) }
        }
        return name
    }

    /// Pente du terrain entre la gauche et la droite de la voiture, en degrés.
    /// Mapbox incline le modèle selon le relief brut, alors qu'une vraie route est à plat en largeur.
    private func sideTilt(of car: CarPose) -> Double {
        let plane = LocalPlane(origin: car.coordinate)
        let right = PlanePoint.direction(bearing: car.bearing + 90) * 3
        guard let high = map.elevation(at: plane.coordinate(right * -1)),
              let low = map.elevation(at: plane.coordinate(right)) else { return 0 }
        return atan2(high - low, 6) * 180 / .pi
    }

    private func attempt(_ work: () throws -> Void) {
        do { try work() } catch { assertionFailure("Carte non mise à jour : \(error)") }
    }
}
