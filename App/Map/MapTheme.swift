import MapboxMaps
import UIKit

/// Toutes les couleurs de la carte et de ses boutons. Les valeurs par défaut forment le thème de nuit,
/// relevé sur la vidéo de référence ; les autres thèmes ne redéfinissent que ce qui change (voir `MapThemes`).
struct MapTheme {
    /// Thème choisi. Les écrans qui le lisent se mettent à jour quand il change.
    @MainActor static var current: MapTheme { Appearance.shared.theme }
    /// Thème de la carte que l'on voit, pour les boutons posés dessus.
    @MainActor static var onScreen: MapTheme { Appearance.shared.onScreen ?? current }

    var name = "nuit"
    var isDark = true
    var route = UIColor(hex: 0x4EE0F7)
    var routeFlat = UIColor(hex: 0x0C9BEA)
    var routeEdge = UIColor(hex: 0x16255A)
    var travelled = UIColor(hex: 0xBDB9BE)
    var currentStreet = UIColor(hex: 0x1F7DB8)
    var turnBubble = UIColor(hex: 0x8FCDE6)
    var turnBubbleText = UIColor(hex: 0x12304A)
    var puck = UIColor(hex: 0x1D46C1)
    var parkText = UIColor(hex: 0xA9C39A)
    var ground = UIColor(hex: 0x222C47)
    var fog = UIColor(hex: 0x2C3560)

    /// Teintes mates des immeubles : violet, bleu ardoise, bleu-vert, mauve.
    var buildings = [0x6A6A9C, 0x5F7898, 0x56778A, 0x6C6690].map { UIColor(hex: $0) }
    /// Toits un peu plus clairs que les murs, dans le même ordre.
    var roofs = [0x8785BE, 0x7C97BB, 0x7199AC, 0x8D86B6].map { UIColor(hex: $0) }
    /// Volumes simples, vus avant l'arrivée des fenêtres : d'en haut, on voit surtout leur toit.
    var volumes = [0x807EB6, 0x758FB2, 0x6A91A4, 0x857EAD].map { UIColor(hex: $0) }
    var paving = UIColor(hex: 0x3E4C7A)
    var plaza = UIColor(hex: 0x465688)
    /// Exactement la couleur affichée des routes de la carte.
    var street = UIColor(hex: 0x6F8CC8)
    var streetGlow = 0.0
    var path = UIColor(hex: 0x5B7FA0)
    var lawn = UIColor(hex: 0x0F6A72)
    var grass = UIColor(hex: 0x127173)
    var wood = UIColor(hex: 0x0B5663)
    var garden = UIColor(hex: 0x1D8280)
    var pitch = UIColor(hex: 0x2A8C8C)
    var pitchLine = UIColor(hex: 0x7CC3BF)
    var hedge = UIColor(hex: 0x2B8A80)
    var water = UIColor(hex: 0x1B4F86)
    var farWater = UIColor(hex: 0x00589A)
    var shallow = UIColor(hex: 0x2C74A8)
    var shore = UIColor(hex: 0x6DB4D6)
    var glint = UIColor(hex: 0x9CCBEF)
    var border = UIColor(hex: 0x8E9BD0)
    var placeText = UIColor(hex: 0xDCE4FF)
    var countryText = UIColor(hex: 0xA9B7EA)
    var runway = UIColor(hex: 0x5B6CA3)
    var taxiway = UIColor(hex: 0x4A588C)
    var land = UIColor(hex: 0x394672)
    var greenspace = UIColor(hex: 0x0D6470)
    var window = UIColor(hex: 0x3B477A)
    var door = UIColor(hex: 0xFFD59A)
    var landmark = UIColor(hex: 0x7579AE)
    var landmarkRoof = UIColor(hex: 0x929CCB)

    // MARK: Lumière

    var ambient = UIColor(hex: 0xDCEAFF)
    var ambientStrength = 0.62
    var sun = UIColor(hex: 0xFFF1E6)
    var sunStrength = 0.42
    var shadow = 0.26
    /// Écart entre le soleil et la verticale, en degrés.
    var sunTilt = 38.0
    /// Part des fenêtres allumées.
    var litWindows = 0.06
    var landmarkGlass = 0.05

    // MARK: Routes et lieux de la carte

    /// Empreinte au sol des immeubles, sans éclairage : cette valeur donne à l'écran la teinte du trottoir.
    var footprint = UIColor(hex: 0x626BB0)
    var road = UIColor(hex: 0x7690C2)
    var trunk = UIColor(hex: 0x7088C4)
    var motorway = UIColor(hex: 0x6884C0)
    var hillShadow = UIColor(hex: 0x04161F)
    var hillLight = UIColor(hex: 0x2F9A94)
    var hillAccent = UIColor(hex: 0x0A3A44)
    /// Couleurs que Mapbox ne laisse pas régler, remplacées par `MapPalette`.
    var palette = MapPalette.Rules()
    /// Matières des modèles 3D à repeindre, par nom ; vide : couleurs d'origine.
    var materials: [String: Int] = [:]

    // MARK: Étiquettes et boutons

    var sideStreet = UIColor(red: 0.2, green: 0.24, blue: 0.4, alpha: 1)
    var sideStreetEdge = UIColor(red: 0.55, green: 0.61, blue: 0.82, alpha: 1)
    var sideStreetText = UIColor(hex: 0xDDE3F7)
    var glow = UIColor(red: 0.62, green: 0.91, blue: 1, alpha: 1)
    var control = UIColor(hex: 0x222C47)
    var controlText = UIColor.white
    /// Texte posé sur la couleur vive des boutons.
    var onAccent = UIColor(hex: 0x12304A)
    /// Socle de la voiture dans le garage.
    var stand = UIColor(hex: 0x33406A)
    var standShadow = 0.45

    func style(detailedRoads: Bool) -> MapStyle {
        .standard(
            lightPreset: .day,
            showPointOfInterestLabels: false,
            showTransitLabels: false,
            showPlaceLabels: false,
            showRoadLabels: false,
            showPedestrianRoads: false,
            colorBuildings: StyleColor(footprint),
            colorCommercial: StyleColor(land),
            colorEducation: StyleColor(land),
            colorGreenspace: StyleColor(greenspace),
            colorHdRoads: StyleColor(street),
            colorIndustrial: StyleColor(land),
            colorLand: StyleColor(land),
            colorMedical: StyleColor(land),
            colorMotorways: StyleColor(motorway),
            colorRoads: StyleColor(road),
            colorTrunks: StyleColor(trunk),
            colorWater: StyleColor(water),
            show3dBuildings: false,
            show3dLandmarks: false, // Ajoutés par `CityScene`, dans nos couleurs.
            show3dTrees: false, // Remplacés par nos arbres.
            showAdminBoundaries: false,
            showHdRoads: detailedRoads,
            showLandmarkIconLabels: false,
            showLandmarkIcons: false
        )
    }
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
