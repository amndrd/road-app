import CoreLocation

/// Une manœuvre ou un changement de rue, placé sur l'itinéraire.
struct RouteStep: Equatable {
    enum Turn: Equatable {
        case left, right, slightLeft, slightRight, roundabout, straight, arrival
    }

    let distance: Double
    let street: String
    let turn: Turn
    /// Texte de la bulle posée sur la carte : numéro de sortie ou rue à prendre.
    let label: String
    /// Allure de la simulation, en m/s. Ne doit jamais être affichée.
    let cruise: Double
}
