import CoreLocation

/// Itinéraire enregistré, lissé et mesuré en mètres depuis le départ.
struct RoutePath {
    let coordinates: [CLLocationCoordinate2D]
    let plane: LocalPlane
    private(set) var steps: [RouteStep] = []
    private(set) var signals: [CLLocationCoordinate2D] = []
    private(set) var cameras: [CLLocationCoordinate2D] = []
    private let points: [PlanePoint]
    private let distances: [Double]

    var length: Double { distances.last ?? 0 }

    init?(coordinates raw: [CLLocationCoordinate2D]) {
        guard let first = raw.first else { return nil }
        let plane = LocalPlane(origin: first)
        var pts: [PlanePoint] = []
        for p in raw.map(plane.point) where pts.last.map({ ($0 - p).length > 0.5 }) ?? true { pts.append(p) }
        guard pts.count >= 2 else { return nil }
        // Le tracé source est une ligne brisée : on arrondit ses angles.
        for _ in 0..<3 { pts = Self.cutCorners(pts) }

        var total = 0.0
        var distances = [0.0]
        for (a, b) in zip(pts, pts.dropFirst()) {
            total += (b - a).length
            distances.append(total)
        }
        self.plane = plane
        self.points = pts
        self.distances = distances
        self.coordinates = pts.map(plane.coordinate)
    }

    static func load(named name: String, in bundle: Bundle = .main) -> RoutePath? {
        struct Feature: Decodable {
            struct Geometry: Decodable { let coordinates: [[Double]] }
            struct Step: Decodable {
                let type: String
                let modifier: String
                let street: String
                let location: [Double]
                let label: String
                let cruise: Double
            }
            struct Properties: Decodable {
                let steps: [Step]
                let signals: [[Double]]
                let cameras: [[Double]]
            }
            let geometry: Geometry
            let properties: Properties
        }
        func coordinate(_ pair: [Double]) -> CLLocationCoordinate2D? {
            pair.count >= 2 ? CLLocationCoordinate2D(latitude: pair[1], longitude: pair[0]) : nil
        }
        guard let url = bundle.url(forResource: name, withExtension: "geojson"),
              let data = try? Data(contentsOf: url),
              let feature = try? JSONDecoder().decode(Feature.self, from: data),
              var path = RoutePath(coordinates: feature.geometry.coordinates.compactMap(coordinate)) else { return nil }
        var distance = 0.0
        for step in feature.properties.steps {
            guard let location = coordinate(step.location) else { continue }
            distance = step.type == "arrive"
                ? path.length
                : path.distance(nearest: path.plane.point(location), from: distance, window: path.length)
            path.steps.append(RouteStep(distance: distance, street: step.street,
                                        turn: Self.turn(type: step.type, modifier: step.modifier),
                                        label: step.label, cruise: step.cruise))
        }
        path.signals = feature.properties.signals.compactMap(coordinate)
        path.cameras = feature.properties.cameras.compactMap(coordinate)
        return path
    }

    private static func turn(type: String, modifier: String) -> RouteStep.Turn {
        switch type {
        case "arrive": return .arrival
        case "roundabout", "rotary": return .roundabout
        case "depart", "new name", "exit roundabout", "exit rotary": return .straight
        default: break
        }
        switch modifier {
        case "left", "sharp left", "uturn": return .left
        case "right", "sharp right": return .right
        case "slight left": return .slightLeft
        case "slight right": return .slightRight
        default: return .straight
        }
    }

    func step(at distance: Double) -> RouteStep? {
        steps.last { $0.distance <= distance + 1 && $0.turn != .arrival } ?? steps.first
    }

    /// Distance parcourue au point du tracé le plus proche, cherché un peu devant la dernière position connue.
    func distance(nearest p: PlanePoint, from start: Double, window: Double = 60) -> Double {
        var i = max(distances.partitioningIndex { $0 > start } - 1, 0)
        var best = (gap: Double.infinity, distance: start)
        while i < points.count - 1, distances[i] <= start + window {
            let a = points[i], ab = points[i + 1] - a, ap = p - a
            let t = min(max((ap.x * ab.x + ap.y * ab.y) / (ab.x * ab.x + ab.y * ab.y), 0), 1)
            let gap = (ap - ab * t).length
            if gap < best.gap { best = (gap, distances[i] + ab.length * t) }
            i += 1
        }
        return max(best.distance, start)
    }

    func point(at distance: Double) -> PlanePoint {
        let d = min(max(distance, 0), length)
        var low = 0
        var high = distances.count - 1
        while high - low > 1 {
            let mid = (low + high) / 2
            if distances[mid] <= d { low = mid } else { high = mid }
        }
        let t = (d - distances[low]) / (distances[high] - distances[low])
        return points[low] + (points[high] - points[low]) * t
    }

    /// Cap mesuré sur quelques mètres, pour ne pas suivre chaque petit segment.
    func bearing(at distance: Double, span: Double = 6) -> Double {
        let d = min(max(distance, 0), length)
        return (point(at: d + span / 2) - point(at: d - span / 2)).bearing
    }

    private static func cutCorners(_ p: [PlanePoint]) -> [PlanePoint] {
        var out = [p[0]]
        for (a, b) in zip(p, p.dropFirst()) {
            out.append(a + (b - a) * 0.25)
            out.append(a + (b - a) * 0.75)
        }
        out.append(p[p.count - 1])
        return out
    }
}

private extension Array {
    /// Premier index dont l'élément vérifie la condition, dans un tableau trié.
    func partitioningIndex(where matches: (Element) -> Bool) -> Int {
        var low = 0, high = count
        while low < high {
            let mid = (low + high) / 2
            if matches(self[mid]) { high = mid } else { low = mid + 1 }
        }
        return low
    }
}
