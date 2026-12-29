import CoreLocation

/// Une manœuvre ou un changement de rue, placé sur l'itinéraire.
struct RouteStep: Equatable {
    enum Turn: Equatable {
        case left, right, slightLeft, slightRight, roundabout, straight, arrival
    }

    let distance: Double
    let street: String
    let turn: Turn
}

/// Ce que l'écran affiche. Arrondi, pour ne redessiner l'interface que lorsque le texte change.
/// Ne contient volontairement ni vitesse ni durée.
struct DriveInfo: Equatable {
    var street = ""
    var nextTurn: RouteStep.Turn = .straight
    var nextStreet = ""
    var metersToTurn = 0
    var hundredsOfMetersLeft = 0

    init(steps: [RouteStep], distance: Double, length: Double) {
        street = steps.last { $0.distance <= distance + 1 && $0.turn != .arrival }?.street ?? ""
        hundredsOfMetersLeft = Int((max(length - distance, 0) / 100).rounded(.up))
        let next = steps.first { $0.distance > distance + 1 && $0.turn != .straight }
        nextTurn = next?.turn ?? .arrival
        nextStreet = next?.street ?? street
        let gap = max((next?.distance ?? length) - distance, 0)
        let step = gap < 200 ? 10.0 : 50.0
        metersToTurn = Int((gap / step).rounded() * step)
    }
}
