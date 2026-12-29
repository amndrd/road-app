@_spi(Experimental) import MapboxMaps // pour lineWidthUnit
import SwiftUI

struct DriveMapView: View {
    let controller: DriveController
    let camera: CameraPreset
    let theme: MapTheme

    private static let carSource = "car"
    private static let carModel = "car-model"
    private static let carURL = Bundle.main.url(forResource: "car-grey", withExtension: "glb")

    private static let relief: RasterDemSource = {
        var source = RasterDemSource(id: "relief")
        source.url = "mapbox://mapbox.mapbox-terrain-dem-v1"
        source.tileSize = 514
        source.maxzoom = 14
        return source
    }()

    private static let routeLayers = ["route-glow", "route-line"]

    private static func route(_ coordinates: [CLLocationCoordinate2D]) -> GeoJSONSource {
        var source = GeoJSONSource(id: "route")
        source.data = .geometry(.lineString(LineString(coordinates)))
        source.lineMetrics = true // nécessaire pour effacer la partie parcourue
        return source
    }

    /// Presque à l'échelle de près ; en reculant, la voiture garde sa taille à l'écran pour rester visible.
    private static let carScale = Exp(.interpolate) {
        Exp(.exponential) { 0.5 }
        Exp(.zoom)
        15.0
        [15.9, 15.9, 15.9]
        18.6
        [1.3, 1.3, 1.3]
    }

    var body: some View {
        GeometryReader { geometry in
            MapReader { proxy in
                Map(initialViewport: .camera(center: controller.start.car.coordinate,
                                             zoom: camera.zoom,
                                             bearing: controller.start.cameraBearing,
                                             pitch: camera.pitch)) {
                    if camera.showsTerrain {
                        Self.relief
                        Terrain(sourceId: "relief").exaggeration(1)
                    }

                    Atmosphere()
                        .range(start: 0.6, end: 7)
                        .color(theme.fog)
                        .highColor(theme.sky)
                        .spaceColor(theme.sky)
                        .horizonBlend(0.08)
                        .starIntensity(0)

                    Self.route(controller.path.coordinates)
                    LineLayer(id: Self.routeLayers[0], source: "route")
                        .lineColor(MapTheme.accent)
                        .lineWidth(5)
                        .lineWidthUnit(.meters)
                        .lineBlur(14)
                        .lineOpacity(theme.glowOpacity)
                        .lineEmissiveStrength(1)
                        .slot(.middle)
                    LineLayer(id: Self.routeLayers[1], source: "route")
                        .lineColor(MapTheme.accent)
                        .lineWidth(1.7)
                        .lineWidthUnit(.meters)
                        .lineJoin(.round)
                        .lineEmissiveStrength(1)
                        .slot(.middle)

                    if let model = Self.model(for: controller.start.car) {
                        ModelSource(id: Self.carSource).models([model])
                        ModelLayer(id: "car-layer", source: Self.carSource)
                            .modelType(.locationIndicator)
                            .modelScale(Self.carScale)
                            .modelEmissiveStrength(theme.carEmission)
                    }
                }
                .mapStyle(theme.style)
                .gestureOptions(GestureOptions(panEnabled: false,
                                               pinchEnabled: false,
                                               rotateEnabled: false,
                                               pitchEnabled: false,
                                               doubleTapToZoomInEnabled: false,
                                               doubleTouchToZoomOutEnabled: false,
                                               quickZoomEnabled: false))
                .ornamentOptions(OrnamentOptions(scaleBar: .init(visibility: .hidden),
                                                 compass: .init(visibility: .hidden),
                                                 logo: .init(margins: CGPoint(x: 16, y: 6)),
                                                 attributionButton: .init(margins: CGPoint(x: 10, y: 0))))
                .onStyleLoaded { _ in
                    // Voiture dans le bas de l'écran : on voit loin devant.
                    let padding = UIEdgeInsets(top: geometry.size.height * 0.22, left: 0, bottom: 0, right: 0)
                    controller.onFrame = { [weak map = proxy.map, weak controller, camera] frame in
                        guard let map, let controller else { return }
                        Self.apply(frame, of: controller, to: map, camera: camera, padding: padding)
                    }
                    controller.refresh()
                }
            }
        }
        .ignoresSafeArea()
        .onDisappear { controller.pause() }
    }

    private static func model(for car: CarPose) -> Model? {
        guard let carURL else { return nil }
        // L'avant du modèle pointe à l'opposé du nord, d'où les 180°.
        return Model(id: carModel,
                     uri: carURL,
                     position: [car.coordinate.longitude, car.coordinate.latitude],
                     orientation: [0, 0, car.bearing + 180])
    }

    /// Pente du terrain entre la gauche et la droite de la voiture, en degrés.
    /// Mapbox incline le modèle selon le relief brut, alors qu'une vraie route est à plat en largeur.
    private static func sideTilt(of car: CarPose, on map: MapboxMap) -> Double {
        let plane = LocalPlane(origin: car.coordinate)
        let right = PlanePoint.direction(bearing: car.bearing + 90) * 3
        guard let high = map.elevation(at: plane.coordinate(right * -1)),
              let low = map.elevation(at: plane.coordinate(right)) else { return 0 }
        return atan2(high - low, 6) * 180 / .pi
    }

    @MainActor
    private static func apply(_ frame: DriveEngine.Frame,
                              of controller: DriveController, to map: MapboxMap, camera: CameraPreset, padding: UIEdgeInsets) {
        if let carURL {
            let model: [String: Any] = [
                "uri": carURL.absoluteString,
                "position": [frame.car.coordinate.longitude, frame.car.coordinate.latitude],
                "orientation": [0, sideTilt(of: frame.car, on: map), frame.car.bearing + 180]
            ]
            do {
                try map.setSourceProperty(for: carSource, property: "models", value: [carModel: model])
            } catch {
                assertionFailure("Voiture non mise à jour : \(error)")
            }
        }
        // Le ruban ne se dessine que devant la voiture.
        let done = min(frame.distance / controller.path.length, 1)
        for layer in routeLayers {
            try? map.setLayerProperty(for: layer, property: "line-trim-offset", value: [0, done])
        }
        map.setCamera(to: CameraOptions(center: frame.car.coordinate,
                                        padding: padding,
                                        zoom: camera.zoom - controller.zoomOut,
                                        bearing: frame.cameraBearing,
                                        pitch: camera.pitch(zoomOut: controller.zoomOut)))
    }
}
