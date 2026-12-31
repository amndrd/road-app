import CoreLocation

/// Balade libre : le chemin des dernières minutes, gardé en mémoire juste pour dessiner la trace derrière la voiture.
struct FreeTrail {
    private static let spacing = 2.0
    private static let longest = 1200.0
    private var points: [(place: PlanePoint, height: Double)] = []

    mutating func add(_ place: PlanePoint, height: Double) {
        if let last = points.last {
            let gap = (place - last.place).length
            if gap < Self.spacing { return }
            // La position a sauté, après un tunnel ou en se garant : on ne trace pas de ligne à travers la ville.
            if gap > 10 { points = [] }
        }
        points.append((place, height))
        if Double(points.count) * Self.spacing > Self.longest { points.removeFirst() }
    }

    /// Du plus ancien au plus récent, entre l'arrière de la voiture (`gap`) et la longueur voulue.
    func line(to car: PlanePoint, gap: Double, length: Double) -> (points: [PlanePoint], from: Double, to: Double)? {
        var line: [PlanePoint] = [], travelled = 0.0, previous = car, heights: [Double] = []
        for (place, height) in points.reversed() {
            let step = (place - previous).length
            if travelled + step >= gap {
                if line.isEmpty, step > 0 {
                    line.append(previous + (place - previous) * ((gap - travelled) / step))
                    heights.append(height)
                }
                line.append(place)
                heights.append(height)
            }
            travelled += step
            previous = place
            if travelled > gap + length { break }
        }
        guard line.count > 2, let from = heights.last, let to = heights.first else { return nil }
        return (line.reversed(), from, to)
    }
}
