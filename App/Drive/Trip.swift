import CoreLocation
import Foundation

/// Ce que suit la voiture : la vraie position, ou un trajet de démonstration.
enum Trip: Hashable {
    case live
    case demo(DemoRoute)

    private static let key = "suit-ma-position"

    /// On retient seulement le choix, jamais la position.
    static var initial: Trip {
        let store = UserDefaults.standard
        if let name = store.string(forKey: "route") { return DemoRoute(rawValue: name).map(Trip.demo) ?? .live }
        return store.bool(forKey: key) ? .live : .demo(.initial)
    }

    func remember() { UserDefaults.standard.set(self == .live, forKey: Self.key) }
}

/// Une mesure brute du GPS. `course` et `speed` manquent souvent à l'arrêt.
struct GPSReading {
    var time: TimeInterval
    var coordinate: CLLocationCoordinate2D
    /// Rayon d'incertitude, en mètres.
    var accuracy: Double
    var course: Double?
    /// En m/s, seulement pour l'animation : ne doit jamais être affichée.
    var speed: Double?
}
