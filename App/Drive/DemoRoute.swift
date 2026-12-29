import Foundation

/// Lieux de démonstration, pour juger le rendu sans rouler.
enum DemoRoute: String, CaseIterable, Identifiable {
    case seattle
    case brussels = "bruxelles"
    case brusselsHighway = "bruxelles-autoroute"
    case paris
    case newYork = "new-york"
    case mountain = "route-des-cretes"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .seattle: "Seattle, autoroute I-5"
        case .brussels: "Bruxelles, centre"
        case .brusselsHighway: "Bruxelles, autoroute E40"
        case .paris: "Paris, Champs-Élysées"
        case .newYork: "New York, Manhattan"
        case .mountain: "Vosges, route des Crêtes"
        }
    }

    /// Le relief déforme le bord des routes : on ne le garde que là où le paysage le justifie.
    var showsTerrain: Bool { self == .mountain }

    /// Lieu de départ ; lancer avec « -route paris » pour en choisir un autre.
    static var initial: DemoRoute {
        UserDefaults.standard.string(forKey: "route").flatMap(DemoRoute.init) ?? .seattle
    }
}
