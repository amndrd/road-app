import MapboxMaps
import UIKit

/// Couleurs relevées sur la vidéo de référence. Version sombre ; la version claire viendra ensuite.
enum MapTheme {
    static let route = UIColor(hex: 0x4EE0F7)
    static let routeFlat = UIColor(hex: 0x0C9BEA)
    static let routeEdge = UIColor(hex: 0x16255A)
    static let travelled = UIColor(hex: 0xBDB9BE)
    static let currentStreet = UIColor(hex: 0x1F7DB8)
    static let turnBubble = UIColor(hex: 0x8FCDE6)
    static let turnBubbleText = UIColor(hex: 0x12304A)
    static let puck = UIColor(hex: 0x1D46C1)
    static let parkText = UIColor(hex: 0xA9C39A)
    static let ground = UIColor(hex: 0x222C47)
    static let fog = UIColor(hex: 0x2C3560)

    /// Teintes mates des immeubles : violet, bleu ardoise, bleu-vert, mauve.
    static let buildings = [0x6A6A9C, 0x5F7898, 0x56778A, 0x6C6690].map { UIColor(hex: $0) }
    /// Toits un peu plus clairs que les murs, dans le même ordre.
    static let roofs = [0x8785BE, 0x7C97BB, 0x7199AC, 0x8D86B6].map { UIColor(hex: $0) }
    /// Volumes simples, vus avant l'arrivée des fenêtres : d'en haut, on voit surtout leur toit.
    static let volumes = [0x807EB6, 0x758FB2, 0x6A91A4, 0x857EAD].map { UIColor(hex: $0) }
    static let paving = UIColor(hex: 0x3E4C7A)
    static let plaza = UIColor(hex: 0x465688)
    /// Exactement la couleur affichée des routes de la carte.
    static let street = UIColor(hex: 0x6F8CC8)
    static let streetGlow = 0.0
    static let path = UIColor(hex: 0x5B7FA0)
    static let lawn = UIColor(hex: 0x0F6A72)
    static let grass = UIColor(hex: 0x127173)
    static let wood = UIColor(hex: 0x0B5663)
    static let garden = UIColor(hex: 0x1D8280)
    static let pitch = UIColor(hex: 0x2A8C8C)
    static let pitchLine = UIColor(hex: 0x7CC3BF)
    static let hedge = UIColor(hex: 0x2B8A80)
    static let water = UIColor(hex: 0x1B4F86)
    static let farWater = UIColor(hex: 0x00589A)
    static let shallow = UIColor(hex: 0x2C74A8)
    static let shore = UIColor(hex: 0x6DB4D6)
    static let glint = UIColor(hex: 0x9CCBEF)
    static let border = UIColor(hex: 0x8E9BD0)
    static let placeText = UIColor(hex: 0xDCE4FF)
    static let countryText = UIColor(hex: 0xA9B7EA)
    static let runway = UIColor(hex: 0x5B6CA3)
    static let taxiway = UIColor(hex: 0x4A588C)
    static let land = UIColor(hex: 0x394672)
    static let greenspace = UIColor(hex: 0x0D6470)
    static let window = UIColor(hex: 0x3B477A)
    static let door = UIColor(hex: 0xFFD59A)
    static let landmark = UIColor(hex: 0x7579AE)
    static let landmarkRoof = UIColor(hex: 0x929CCB)

    static func style(detailedRoads: Bool) -> MapStyle {
        .standard(
            lightPreset: .day,
            showPointOfInterestLabels: false,
            showTransitLabels: false,
            showPlaceLabels: false,
            showRoadLabels: false,
            showPedestrianRoads: false,
            colorBuildings: color(0x626BB0), // Empreinte au sol, sans éclairage : cette valeur donne à l'écran la teinte du trottoir.
            colorCommercial: StyleColor(land),
            colorEducation: StyleColor(land),
            colorGreenspace: StyleColor(greenspace),
            colorHdRoads: color(0x6F8CC8),
            colorIndustrial: StyleColor(land),
            colorLand: StyleColor(land),
            colorMedical: StyleColor(land),
            colorMotorways: color(0x6884C0),
            colorRoads: color(0x7690C2),
            colorTrunks: color(0x7088C4),
            colorWater: color(0x1B4F86),
            show3dBuildings: false,
            show3dLandmarks: false, // Ajoutés par `CityScene`, dans nos couleurs.
            show3dTrees: false, // Remplacés par nos arbres.
            showAdminBoundaries: false,
            showHdRoads: detailedRoads,
            showLandmarkIconLabels: false,
            showLandmarkIcons: false
        )
    }

    private static func color(_ value: UInt32) -> StyleColor { StyleColor(UIColor(hex: Int(value))) }
}

extension UIColor {
    convenience init(hex: Int) {
        self.init(red: CGFloat(hex >> 16 & 0xFF) / 255,
                  green: CGFloat(hex >> 8 & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: 1)
    }

    /// 0xRRVVBB, dans l'espace sRGB.
    var hex: Int {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        return [r, g, b].reduce(0) { $0 << 8 | Int((min(max($1, 0), 1) * 255).rounded()) }
    }

    func mixed(with other: UIColor, _ t: Double) -> UIColor {
        func parts(_ color: UIColor) -> [CGFloat] {
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            color.getRed(&r, green: &g, blue: &b, alpha: &a)
            return [r, g, b, a]
        }
        let c = zip(parts(self), parts(other)).map { $0 + ($1 - $0) * t }
        return UIColor(red: c[0], green: c[1], blue: c[2], alpha: c[3])
    }
}
