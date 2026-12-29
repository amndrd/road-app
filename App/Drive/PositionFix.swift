import CoreLocation

/// Une position telle qu'un GPS la fournit, environ une fois par seconde.
/// `speed` (m/s) sert uniquement à l'animation : elle ne doit jamais être affichée.
struct PositionFix {
    let time: TimeInterval
    let coordinate: CLLocationCoordinate2D
    let course: Double
    let speed: Double
}

struct CarPose {
    var coordinate: CLLocationCoordinate2D
    var bearing: Double
}
