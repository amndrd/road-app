import Foundation

/// La voiture choisie et ses couleurs (0xRRVVBB).
struct CarStyle: Codable, Equatable {
    var modelID = "berline"
    var paint = 0xE4E6EA
    /// Bandes et toit ; `nil` = même couleur que la carrosserie.
    var accent: Int?
    var rims = 0x8A9099

    var model: CarModel { .named(modelID) }

    /// Couleur de chaque matière du modèle que l'on peut changer.
    var colors: [String: Int] { ["Paint": paint, "Accent": accent ?? paint, "Rim": rims] }

    static let paints = [0xE4E6EA, 0x8E949E, 0x2B2F38, 0xC62828, 0xE8702A, 0xF2C230, 0x2E7D4F, 0x1F9FB5, 0x2456C8, 0x6B3FA0]
    static let accents = [0x14171D, 0xF4F5F7, 0xC62828, 0xE8702A, 0xF2C230, 0x4EE0F7, 0x2456C8]
    static let rimColors = [0x8A9099, 0xE4E6EA, 0x20242B, 0xB08A3C, 0xC62828]
}

/// Rotation des roues sur la carte.
struct WheelSpin {
    /// Au-delà, l'œil verrait les dix rayons tourner à l'envers d'une image à l'autre.
    static let maximumStep = 16.0
    private(set) var angle = 0.0
    private var distance: Double?

    /// `radius` : rayon affiché, agrandi comme la voiture.
    mutating func roll(to newDistance: Double, radius: Double) {
        defer { distance = newDistance }
        guard let distance, newDistance > distance else { return }
        let step = (newDistance - distance) / radius * 180 / .pi
        angle = (angle + min(step, Self.maximumStep)).truncatingRemainder(dividingBy: 360)
    }
}
