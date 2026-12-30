import Foundation

/// Rues ouvertes aux voitures autour de la position, pour y poser la voiture.
struct RoadNetwork {
    struct Road {
        var name: String
        var isOneWay: Bool
        /// Allée de parking ou accès privé : on ne la choisit que si rien d'autre ne convient.
        var isMinor: Bool
        var points: [PlanePoint]
    }

    struct Match {
        var point: PlanePoint
        var bearing: Double
        var name: String
        var isOneWay = false
        /// Écart entre la direction de la voiture et celle de la rue, en degrés.
        var turn = 0.0
    }

    var roads: [Road] = []
    var drivesOnLeft = false

    /// Seulement les rues proches, pour pouvoir chercher à chaque image.
    func near(_ p: PlanePoint, within reach: Double) -> RoadNetwork {
        var network = self
        network.roads = roads.filter { road in
            zip(road.points, road.points.dropFirst()).contains { a, b in
                min(a.x, b.x) - reach < p.x && max(a.x, b.x) + reach > p.x && min(a.y, b.y) - reach < p.y && max(a.y, b.y) + reach > p.y
            }
        }
        return network
    }

    /// La rue la plus plausible : proche, dans le sens de la marche, et de préférence celle où l'on était déjà.
    /// `farthest` : en cherchant loin où la voiture est garée, on évite aussi les accès privés, qui passent parfois sous un immeuble.
    func match(_ p: PlanePoint, course: Double, isCourseKnown: Bool, accuracy: Double, previous: Match?, farthest: Double = 40) -> Match? {
        let reach = min(max(accuracy * 1.2, 18), farthest)
        var best: (score: Double, match: Match)?
        for road in roads {
            for (a, b) in zip(road.points, road.points.dropFirst()) {
                guard min(a.x, b.x) - reach < p.x, max(a.x, b.x) + reach > p.x,
                      min(a.y, b.y) - reach < p.y, max(a.y, b.y) + reach > p.y else { continue }
                let ab = b - a, ap = p - a, square = ab.x * ab.x + ab.y * ab.y
                guard square > 0 else { continue }
                let t = min(max((ap.x * ab.x + ap.y * ab.y) / square, 0), 1)
                let point = a + ab * t, gap = (p - point).length
                guard gap < reach else { continue }

                var bearing = ab.bearing, score = gap
                // Une voiture garée dont on ignore le sens est dans celui de la circulation.
                if abs(Angle.delta(from: course, to: bearing)) > 90, isCourseKnown || !road.isOneWay {
                    bearing = Angle.normalized(bearing + 180)
                    if road.isOneWay, isCourseKnown { score += 15 }
                }
                let turn = abs(Angle.delta(from: course, to: bearing))
                if isCourseKnown {
                    guard turn < 60 else { continue }
                    score += turn / 3
                }
                if road.isMinor { score += farthest > 40 ? 60 : 6 }
                if road.name.isEmpty { score += 3 }
                // Deux rues parallèles portent souvent le même nom : c'est la continuité qui compte.
                if let previous, (point - previous.point).length < 3, turn < 30 { score -= 4 }
                if score < best?.score ?? .infinity {
                    best = (score, Match(point: point, bearing: bearing, name: road.name, isOneWay: road.isOneWay, turn: turn))
                }
            }
        }
        return best?.match
    }
}
