import MapboxMaps
import UIKit

/// Élargit les petites rues que la carte dessine trop fines, dans la même couleur que les autres.
@MainActor
final class StreetScene {
    private static let source = "wide-streets", underRails = "wide-streets-tram"
    /// Rues élargies, avec leur largeur maximale en mètres.
    private static let widest = ["street": 9.6, "street_limited": 9.6, "tertiary": 11, "secondary": 12.5]

    private let map: MapboxMap
    private let plane: LocalPlane
    /// Bords de rue où une voiture peut se garer.
    var onKerbs: (([LiveDrive.Kerb]) -> Void)?
    private var lastPlace: PlanePoint?
    private var lastUpdate = Date.distantPast
    private var hasNews = true
    private var isBusy = false
    /// Voir `CityScene.isHurried`.
    var isHurried = true
    private(set) var isDrawn = false

    init(map: MapboxMap, plane: LocalPlane) throws {
        self.map = map
        self.plane = plane
        // Par-dessus les routes de la carte : leurs marquages, prévus pour une rue fine, tomberaient à côté.
        // Avec un tram, dessous : les rails restent entiers.
        for (id, slot, next) in [(Self.source, "middle", MapScene.ID.buildings), (Self.underRails, "bottom", "building-footprints")] {
            var source = GeoJSONSource(id: id)
            source.data = .featureCollection(FeatureCollection(features: []))
            source.tolerance = 0.1
            try map.addSource(source)
            try map.addLayer(with: [
                "id": id, "type": "fill", "source": id, "minzoom": 15.5, "slot": slot,
                "paint": ["fill-color": StyleColor(MapTheme.current.street).rawValue, "fill-emissive-strength": MapTheme.current.streetGlow,
                          "fill-antialias": true] as [String: Any]
            ], layerPosition: .below(next))
        }
    }

    func dataDidLoad() { hasNews = true }

    /// À appeler souvent : ne calcule que s'il y a du nouveau, et hors du fil d'affichage.
    func update(buildings: () -> [CityBuilding]) {
        guard !isBusy, Date().timeIntervalSince(lastUpdate) > (isHurried ? 0.4 : 4), map.sourceExists(withId: MapScene.ID.detailedRoads) else { return }
        let place = plane.point(map.cameraState.center)
        guard hasNews || (lastPlace.map { (place - $0).length > 200 } ?? true), map.cameraState.zoom > 15.5 else { return }
        let known = buildings()
        guard !known.isEmpty else { return }
        (isBusy, hasNews, lastPlace, lastUpdate) = (true, false, place, Date())
        let plane = plane
        Task { [weak self] in
            var found: [QueriedSourceFeature] = []
            for part in 0..<4 {
                found += await self?.read(part: part, of: 4) ?? []
                try? await Task.sleep(for: .milliseconds(25))
            }
            let detailed = await self?.readDetails() ?? []
            let tram: [Any] = ["all", ["==", ["geometry-type"], "LineString"], ["==", ["get", "structure"], "none"], ["==", ["get", "type"], "tram"]]
            let rails = await self?.read(tram) ?? []
            let (over, under, kerbs) = await Task.detached(priority: .utility) { [found] in
                let near = Outline.Box(low: place, high: place).widened(by: 600)
                let (surfaces, raised) = Self.surfaces(detailed, plane, near)
                // Là où la carte détaillée n'est pas encore arrivée, on attend : une avenue changerait sinon de largeur sous nos yeux.
                let covered = Outline.Box(around: surfaces.flatMap { $0 }).widened(by: 30)
                let walls = known.filter { near.contains($0.center) && $0.design != .shed }.flatMap { $0.pieces.flatMap(\.walls) }
                let streets = Self.streets(found, plane).filter { street in
                    street.points.contains(where: near.contains) && (surfaces.isEmpty || street.points.allSatisfy(covered.contains))
                }
                let bands = StreetWidth.bands(streets, walls: walls, surfaces: surfaces, raised: raised, rails: ParkFurniture.lines(rails, plane))
                func features(_ rings: [[PlanePoint]]) -> FeatureCollection {
                    FeatureCollection(features: rings.map { ring in
                        let line = ring.map(plane.coordinate)
                        return Feature(geometry: .polygon(Polygon([line + [line[0]]])))
                    })
                }
                return (features(bands.flatMap(\.rings)), features(bands.flatMap(\.under)), bands.map { LiveDrive.Kerb(points: $0.points, offset: $0.width / 2 - 1.1) })
            }.value
            guard let self else { return }
            isBusy = false
            onKerbs?(kerbs)
            map.updateGeoJSONSource(withId: Self.source, geoJSON: .featureCollection(over))
            map.updateGeoJSONSource(withId: Self.underRails, geoJSON: .featureCollection(under))
            isDrawn = true
        }
    }

    /// Chaussées de la carte détaillée.
    private func readDetails() async -> [QueriedSourceFeature] {
        await withCheckedContinuation { done in
            map.querySourceFeatures(for: MapScene.ID.detailedRoads, options: SourceQueryOptions(sourceLayerIds: ["hd_road_polygon"], filter: ["all"])) {
                done.resume(returning: (try? $0.get()) ?? [])
            }
        }
    }

    /// Chaussées au sol, et ponts.
    private nonisolated static func surfaces(_ found: [QueriedSourceFeature], _ plane: LocalPlane, _ near: Outline.Box) -> (ground: [[PlanePoint]], raised: [[PlanePoint]]) {
        var ground: [[PlanePoint]] = [], raised: [[PlanePoint]] = []
        for item in found {
            let feature = item.queriedFeature.feature
            guard case .string(let kind)?? = feature.properties?["class"], kind == "road" || kind == "bridge" else { continue }
            var level = 0.0
            if case .number(let value)?? = feature.properties?["level"] { level = value }
            let polygons: [Polygon] = switch feature.geometry {
            case .polygon(let polygon): [polygon]
            case .multiPolygon(let group): group.polygons
            default: []
            }
            for ring in polygons.compactMap({ $0.coordinates.first?.dropLast().map(plane.point) }) where ring.contains(where: near.contains) {
                if level > 0 || kind == "bridge" { raised.append(ring) } else { ground.append(ring) }
            }
        }
        return (ground, raised)
    }

    private func read(part: Int, of parts: Int) async -> [QueriedSourceFeature] {
        let filter: [Any] = ["all", ["==", ["geometry-type"], "LineString"], ["==", ["get", "structure"], "none"],
                             ["match", ["get", "class"], Array(Self.widest.keys), true, false],
                             ["==", ["%", ["to-number", ["id"], 0], parts], part]]
        return await read(filter)
    }

    private func read(_ filter: [Any]) async -> [QueriedSourceFeature] {
        await withCheckedContinuation { done in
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
            var id = 0.0
            if case .number(let number)? = feature.identifier { id = number }
            return lines.map { .init(id: id, points: $0.map(plane.point), widest: widest[text("class")] ?? 9.6) }
        }
    }
}
