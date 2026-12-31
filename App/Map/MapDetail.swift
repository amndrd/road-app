/// Quantité de choses dessinées sur la carte, la même pour tous les styles.
enum MapDetail: String, CaseIterable, Identifiable {
    case light, normal, full

    var id: Self { self }

    var title: String {
        switch self {
        case .light: "Épuré"
        case .normal: "Normal"
        case .full: "Détaillé"
        }
    }

    var summary: String {
        switch self {
        case .light: "Des volumes simples, sans fenêtres ni arbres : l'essentiel pour se repérer."
        case .normal: "La ville vivante : façades, toits, arbres et parcs."
        case .full: "La ville vivante, plus des repères : gares, stations-service, parkings, hôpitaux, musées."
        }
    }

    /// Fenêtres, toits et objets posés dessus.
    var hasFacades: Bool { self != .light }

    /// Couches montrées ou cachées selon le niveau. Rues, itinéraire, feux et radars restent toujours là.
    var layers: [(id: String, isVisible: Bool)] {
        ["city-trees", "park-furniture", "park-hedges", "garden-trees", "garden-hedges", "water-glints-a", "water-glints-b", "parks"].map { ($0, self != .light) }
            + [("places", self == .full), ("stations", self == .full)]
    }
}

/// Repères du niveau « Détaillé » : ce qui aide à s'orienter ou sert en voiture, sans publicité ni commerces.
enum MapPlace: String, CaseIterable {
    case fuel, charging, parking, hospital, museum, monument, station

    /// Noms donnés par la carte à ce genre de lieu.
    var kinds: [String] {
        switch self {
        case .fuel: ["fuel"]
        case .charging: ["charging-station"]
        case .parking: ["parking", "parking-garage"]
        case .hospital: ["hospital"]
        case .museum: ["museum", "theatre"]
        case .monument: ["monument", "castle", "landmark", "attraction", "historic"]
        case .station: []
        }
    }

    var symbol: String {
        switch self {
        case .fuel: "fuelpump.fill"
        case .charging: "bolt.fill"
        case .parking: "parkingsign"
        case .hospital: "cross.fill"
        case .museum: "building.columns.fill"
        case .monument: "star.fill"
        case .station: "tram.fill"
        }
    }

    var image: String { "place-\(rawValue)" }
}
