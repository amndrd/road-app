import MapboxMaps
import UIKit

/// Élargit les petites rues sous celles de la carte : une chaussée réaliste, bordée de stationnement un peu plus sombre.
@MainActor
final class StreetScene {
    private static let source = "wide-streets"
    /// Rues élargies, avec leur largeur maximale en mètres.
    private static let widest = ["street": 9.6, "street_limited": 9.6, "tertiary": 11, "secondary": 12.5]

    private let map: MapboxMap
    private let plane: LocalPlane
    /// Là où la carte dessine déjà le vrai bord des routes.
    var detailed = RoadSurfaces() { didSet { hasNews = true } }
    /// Bords de rue où une voiture peut se garer.
    var onKerbs: (([LiveDrive.Kerb]) -> Void)?
    private var lastPlace: PlanePoint?
    private var lastUpdate = Date.distantPast
    private var hasNews = true
    private var isBusy = false
    private var isWaiting = false

    init(map: MapboxMap, plane: LocalPlane) throws {
        self.map = map
        self.plane = plane
        var source = GeoJSONSource(id: Self.source)
        source.data = .featureCollection(FeatureCollection(features: []))
        source.tolerance = 0.1
        try map.addSource(source)
        for (id, width, color) in [("street-parking", "width", MapTheme.parking), ("street-driven", "driven", MapTheme.street)] {
            try map.addLayer(with: [
                "id": id, "type": "line", "source": Self.source, "minzoom": 15, "slot": "bottom",
                "layout": ["line-cap": "round", "line-join": "round"],
                "paint": ["line-color": StyleColor(color).rawValue, "line-emissive-strength": 0.6, "line-width": meters(["get", width]),
                          "line-opacity": ["interpolate", ["linear"], ["zoom"], 15, 0, 16, 1]] as [String: Any]
            ], layerPosition: .below("building-footprints"))
        }
    }

    /// Vraie largeur en mètres à cette latitude, quel que soit le zoom.
    private func meters(_ width: [Any]) -> [Any] {
        let near = 512 * pow(2, 20) / (40_075_017 * cos(plane.origin.latitude * .pi / 180))
        return ["interpolate", ["exponential", 2], ["zoom"], 14, ["*", width, near / 64], 20, ["*", width, near]]
    }

    func dataDidLoad() { hasNews = true }

    /// À appeler souvent : ne calcule que s'il y a du nouveau, et hors du fil d'affichage.
    func update(buildings: () -> [CityBuilding]) {
        guard !isBusy, Date().timeIntervalSince(lastUpdate) > 4 else { return }
        let place = plane.point(map.cameraState.center)
        guard hasNews || (lastPlace.map { (place - $0).length > 200 } ?? true), map.cameraState.zoom > 15 else { return }
        let known = buildings()
        guard !known.isEmpty else { return }
        (isBusy, hasNews, lastPlace, lastUpdate) = (true, false, place, Date())
        let detailed = detailed, plane = plane
        Task { [weak self] in
            var found: [QueriedSourceFeature] = []
            for part in 0..<4 {
                found += await self?.read(part: part, of: 4) ?? []
                try? await Task.sleep(for: .milliseconds(25))
            }
            let (features, kerbs) = await Task.detached(priority: .utility) { [found] in
                let near = Outline.Box(low: place, high: place).widened(by: 700)
                let walls = known.filter { near.contains($0.center) && $0.design != .shed }.flatMap { $0.pieces.flatMap(\.walls) }
                let streets = Self.streets(found, plane).filter { $0.points.contains(where: near.contains) }
                let bands = StreetWidth.bands(streets, walls: walls, surfaces: detailed.surfaces.flatMap(\.rings))
                let features = bands.map { band in
                    var feature = Feature(geometry: .lineString(LineString(band.points.map(plane.coordinate))))
                    feature.properties = ["width": .number(band.width), "driven": .number(band.driven)]
                    return feature
                }
                return (features, bands.map { LiveDrive.Kerb(points: $0.points, offset: $0.width / 2 - 1.1) })
            }.value
            guard let self else { return }
            isBusy = false
            onKerbs?(kerbs)
            map.updateGeoJSONSource(withId: Self.source, geoJSON: .featureCollection(FeatureCollection(features: features)))
        }
    }

    private func read(part: Int, of parts: Int) async -> [QueriedSourceFeature] {
        let filter: [Any] = ["all", ["==", ["geometry-type"], "LineString"], ["==", ["get", "structure"], "none"],
                             ["match", ["get", "class"], Array(Self.widest.keys), true, false],
                             ["==", ["%", ["to-number", ["id"], 0], parts], part]]
        return await withCheckedContinuation { done in
            map.querySourceFeatures(for: "streets", options: SourceQueryOptions(sourceLayerIds: ["road"], filter: filter)) {
                done.resume(returning: (try? $0.get()) ?? [])
            }
        }
    }

    private nonisolated static func streets(_ found: [QueriedSourceFeature], _ plane: LocalPlane) -> [StreetWidth.Street] {
        found.flatMap { item -> [StreetWidth.Street] in
            let feature = item.queriedFeature.feature
            func text(_ key: String) -> String { if case .string(let value)?? = feature.properties?[key] { value } else { "" } }
            let lines: [[CLLocationCoordinate2D]] = switch feature.geometry {
            case .lineString(let line): [line.coordinates]
            case .multiLineString(let group): group.coordinates
            default: []
            }
            return lines.map { .init(points: $0.map(plane.point), widest: widest[text("class")] ?? 9.6, isOneWay: text("oneway") == "true") }
        }
    }
}
