import CoreLocation

/// Point en mètres : x vers l'est, y vers le nord.
struct PlanePoint: Equatable {
    var x: Double
    var y: Double

    static func + (a: Self, b: Self) -> Self { .init(x: a.x + b.x, y: a.y + b.y) }
    static func - (a: Self, b: Self) -> Self { .init(x: a.x - b.x, y: a.y - b.y) }
    static func * (a: Self, k: Double) -> Self { .init(x: a.x * k, y: a.y * k) }

    var length: Double { hypot(x, y) }

    /// La direction perpendiculaire.
    var turned: Self { .init(x: -y, y: x) }

    /// Cap en degrés, 0 = nord, sens horaire.
    var bearing: Double { Angle.normalized(atan2(x, y) * 180 / .pi) }

    static func direction(bearing: Double) -> Self {
        let r = bearing * .pi / 180
        return .init(x: sin(r), y: cos(r))
    }
}

/// Projection plane locale, suffisante à l'échelle d'un parcours.
struct LocalPlane {
    let origin: CLLocationCoordinate2D
    private let metersPerLatitude = 111_195.0
    private var metersPerLongitude: Double { metersPerLatitude * cos(origin.latitude * .pi / 180) }

    init(origin: CLLocationCoordinate2D) { self.origin = origin }

    func point(_ c: CLLocationCoordinate2D) -> PlanePoint {
        .init(x: (c.longitude - origin.longitude) * metersPerLongitude,
              y: (c.latitude - origin.latitude) * metersPerLatitude)
    }

    func coordinate(_ p: PlanePoint) -> CLLocationCoordinate2D {
        .init(latitude: origin.latitude + p.y / metersPerLatitude,
              longitude: origin.longitude + p.x / metersPerLongitude)
    }
}

enum Angle {
    static func normalized(_ degrees: Double) -> Double {
        let r = degrees.truncatingRemainder(dividingBy: 360)
        return r < 0 ? r + 360 : r
    }

    /// Écart signé le plus court, entre -180 et 180.
    static func delta(from a: Double, to b: Double) -> Double {
        let d = normalized(b - a)
        return d > 180 ? d - 360 : d
    }
}
