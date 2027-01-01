import MapboxMaps

/// Lit sur la carte les rues autour de la voiture, pour `RoadNetwork`.
@MainActor
final class RoadReader {
    private static let radius = 450.0
    /// Tout ce qui se conduit : ni sentier, ni rail, ni ferry.
    private static let classes = ["motorway", "motorway_link", "trunk", "trunk_link", "primary", "primary_link", "secondary",
                                  "secondary_link", "tertiary", "tertiary_link", "street", "street_limited", "service", "track"]

    /// Pays où l'on roule à gauche.
    private static let leftHanded: Set = ["GB", "IE", "MT", "CY", "JP", "AU", "NZ", "IN", "PK", "BD", "LK", "NP", "TH", "MY", "SG", "ID",
                                          "HK", "MO", "ZA", "NA", "BW", "ZW", "ZM", "MZ", "KE", "UG", "TZ", "MU", "JM", "TT", "BB", "BS"]

    private let map: MapboxMap
    private let plane: LocalPlane
    private var lastPlace: PlanePoint?
    private var lastRead = Date.distantPast
    private var hasNewData = true
    private var isBusy = false

    init(map: MapboxMap, plane: LocalPlane) {
        self.map = map
        self.plane = plane
    }

    func dataDidLoad() { hasNewData = true }

    /// À appeler souvent : ne lit que si la voiture a avancé ou si la carte a reçu du nouveau.
    func update(around place: PlanePoint, _ done: @escaping (RoadNetwork) -> Void) {
        let hasMoved = lastPlace.map { (place - $0).length > 150 } ?? true
        // De loin, la carte n'a plus que les grands axes, simplifiés : on garde les vraies rues déjà lues.
        guard lastPlace == nil || map.cameraState.zoom > 14 else { return }
        guard !isBusy, hasMoved || hasNewData, Date().timeIntervalSince(lastRead) > 2 else { return }
        (isBusy, hasNewData, lastPlace, lastRead) = (true, false, place, Date())
        let plane = plane
        Task { [weak self] in
            var found: [Feature] = []
            for part in 0..<3 {
                found += await self?.read(part: part, of: 3) ?? []
                try? await Task.sleep(for: .milliseconds(25))
            }
            let network = await Task.detached(priority: .userInitiated) { [found] in
                Self.network(found, plane: plane, around: place)
            }.value
            self?.isBusy = false
            // La carte n'a encore rien reçu ici : on garde les rues déjà connues.
            if !network.roads.isEmpty { done(network) }
        }
    }

    private func read(part: Int, of parts: Int) async -> [Feature] {
        let filter: [Any] = ["all", ["==", ["geometry-type"], "LineString"], ["match", ["get", "class"], Self.classes, true, false],
                             ["==", ["%", ["to-number", ["id"], 0], parts], part]]
        return await withCheckedContinuation { done in
            map.querySourceFeatures(for: "streets", options: SourceQueryOptions(sourceLayerIds: ["road"], filter: filter)) {
                done.resume(returning: ((try? $0.get()) ?? []).map(\.queriedFeature.feature))
            }
        }
    }

    private nonisolated static func network(_ features: [Feature], plane: LocalPlane, around place: PlanePoint) -> RoadNetwork {
        var network = RoadNetwork()
        for feature in features {
            func text(_ key: String) -> String {
                if case .string(let value)?? = feature.properties?[key] { value } else { "" }
            }
            let lines: [[CLLocationCoordinate2D]] = switch feature.geometry {
            case .lineString(let line): [line.coordinates]
            case .multiLineString(let group): group.coordinates
            default: []
            }
            for line in lines {
                let points = line.map(plane.point)
                guard points.count > 1, zip(points, points.dropFirst()).contains(where: { isNear($0, $1, place) }) else { continue }
                if leftHanded.contains(text("iso_3166_1")) { network.drivesOnLeft = true }
                network.roads.append(.init(name: text("name").isEmpty ? StreetName.number(text("ref")) : text("name"), isOneWay: text("oneway") == "true",
                                           isMinor: ["service", "track"].contains(text("class")), points: points))
            }
        }
        return network
    }

    private nonisolated static func isNear(_ a: PlanePoint, _ b: PlanePoint, _ p: PlanePoint) -> Bool {
        min(a.x, b.x) < p.x + radius && max(a.x, b.x) > p.x - radius && min(a.y, b.y) < p.y + radius && max(a.y, b.y) > p.y - radius
    }
}
