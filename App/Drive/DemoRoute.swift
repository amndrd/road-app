import Foundation

/// Parcours de démonstration du prototype.
enum DemoRoute: String {
    case brussels = "bruxelles"
    case mountain = "route-des-cretes"

    /// Allure maximale en m/s : 30 km/h en ville, 54 km/h en montagne.
    var cruise: Double { self == .brussels ? 30 / 3.6 : 15 }

    /// Bruxelles par défaut ; lancer avec « -route route-des-cretes » pour la montagne.
    static var current: DemoRoute {
        UserDefaults.standard.string(forKey: "route").flatMap(DemoRoute.init) ?? .brussels
    }
}
