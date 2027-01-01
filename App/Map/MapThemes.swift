import UIKit

extension MapTheme {
    static let night = MapTheme()

    #if DEBUG
    /// Option de lancement : « -theme ivoire », pour les captures.
    static let forced = UserDefaults.standard.string(forKey: "theme").flatMap { drafts[$0] }
    #endif

    /// Ce que toutes les versions de jour partagent : lumière franche, vitres éteintes, étiquettes foncées.
    static func day(_ name: String, _ adjust: (inout MapTheme) -> Void) -> MapTheme {
        var theme = MapTheme()
        theme.name = name
        theme.isDark = false
        theme.ambient = UIColor(hex: 0xEEF3FF)
        theme.ambientStrength = 0.7
        theme.sun = UIColor(hex: 0xFFF4E2)
        theme.sunStrength = 0.44
        // Mapbox découpe le bord des ombres en escalier : courtes et légères, elles laissent une rue claire nette.
        theme.shadow = 0.18
        theme.sunTilt = 25
        theme.litWindows = 0
        theme.landmarkGlass = 0.6
        theme.route = UIColor(hex: 0x2F7DF6)
        theme.routeFlat = UIColor(hex: 0x2F7DF6)
        theme.routeEdge = UIColor(hex: 0x1B55B8)
        theme.travelled = UIColor(hex: 0x9AA3B2)
        theme.currentStreet = UIColor(hex: 0x1F6FD6)
        theme.turnBubble = UIColor(hex: 0x1F5FBF)
        theme.turnBubbleText = .white
        theme.puck = UIColor(hex: 0x1D5FE0)
        theme.parkText = UIColor(hex: 0x3F7D4E)
        theme.placeText = UIColor(hex: 0x2A3550)
        theme.countryText = UIColor(hex: 0x66718F)
        theme.border = UIColor(hex: 0x8A93AE)
        theme.sideStreet = .white
        theme.sideStreetEdge = UIColor(hex: 0xC3CAD8)
        theme.sideStreetText = UIColor(hex: 0x38435C)
        theme.glow = UIColor(hex: 0x5AA2F7)
        theme.control = .white
        theme.onAccent = .white
        theme.stand = UIColor(hex: 0xA9B6D6)
        theme.standShadow = 0.22
        theme.controlText = UIColor(hex: 0x24304A)
        theme.door = UIColor(hex: 0xB98A5E)
        theme.hillShadow = UIColor(hex: 0x7C8C84)
        theme.hillLight = UIColor(hex: 0xFFFFFF)
        theme.hillAccent = UIColor(hex: 0xA9B8A6)
        theme.palette.isDark = false
        adjust(&theme)
        theme.keepOwnColors()
        return theme
    }

    /// Protège les couleurs de la carte données à Mapbox contre les remplacements de `MapPalette`.
    mutating func keepOwnColors() {
        palette.kept = [land, footprint, street, road, trunk, motorway, water, greenspace].map { color in
            var (r, g, b, a) = (CGFloat.zero, CGFloat.zero, CGFloat.zero, CGFloat.zero)
            color.getRed(&r, green: &g, blue: &b, alpha: &a)
            return (Double(r), Double(g), Double(b))
        }
    }

    #if DEBUG
    static let drafts: [String: MapTheme] = Dictionary(uniqueKeysWithValues: [night, ivory, mist, sunny, classicDay, classicNight, minimalDay, minimalNight].map { ($0.name, $0) })
    #endif

    static func colors(_ values: Int...) -> [UIColor] { values.map { UIColor(hex: $0) } }

    /// Maquette ivoire en plein jour : immeubles blanc cassé, routes gris bleuté.
    static let ivory = day("ivoire") {
        $0.ground = UIColor(hex: 0xF4F0E8)
        $0.fog = UIColor(hex: 0xE4EAF2)
        $0.buildings = colors(0xEDE6DA, 0xE3E4E6, 0xE9DFD3, 0xE6E3EA)
        $0.roofs = colors(0xF7F2E8, 0xEEF0F2, 0xF4EBDF, 0xF1EEF4)
        $0.volumes = colors(0xF3EDE2, 0xEAECEE, 0xF0E6DA, 0xEDEAF0)
        $0.window = UIColor(hex: 0xA9B8CB)
        $0.landmark = UIColor(hex: 0xF1E8D8)
        $0.landmarkRoof = UIColor(hex: 0xE6D8C0)
        $0.land = UIColor(hex: 0xECE7DC)
        $0.paving = UIColor(hex: 0xE4DED2)
        $0.plaza = UIColor(hex: 0xE8E2D7)
        $0.footprint = UIColor(hex: 0xE4DED2)
        $0.street = UIColor(hex: 0xB4BECD)
        $0.road = UIColor(hex: 0xB4BECD)
        $0.trunk = UIColor(hex: 0xA9B5C8)
        $0.motorway = UIColor(hex: 0x9FADC3)
        $0.path = UIColor(hex: 0xD9CDB8)
        $0.runway = UIColor(hex: 0xBCC4D0)
        $0.taxiway = UIColor(hex: 0xD2D6DC)
        green(&$0, grass: 0xBFD9AE, lawn: 0xB3D2A3, wood: 0x9CC293, garden: 0xC9DFB8, hedge: 0x86B283)
        water(&$0, deep: 0x9CCBE8, shallow: 0xB4DAF0, shore: 0xDDF0FA)
        $0.palette.marking = (1, 1, 1)
        $0.palette.yellow = (0.95, 0.95, 0.93)
        $0.palette.airport = (0.90, 0.88, 0.84)
        $0.palette.hedge = (0.52, 0.70, 0.51)
        $0.palette.grey = (0.62, 0.66, 0.72)
    }

    /// Le bleu de la nuit, passé au grand jour : immeubles pastel, sol blanc bleuté.
    static let mist = day("brume") {
        $0.ground = UIColor(hex: 0xF1F4FB)
        $0.fog = UIColor(hex: 0xDFE7F6)
        $0.buildings = colors(0xC9C8E6, 0xC1D2E8, 0xBFDAE0, 0xD3C9E4)
        $0.roofs = colors(0xDEDDF3, 0xD8E5F4, 0xD5E9ED, 0xE5DDF0)
        $0.volumes = colors(0xD6D5EE, 0xCEDDEF, 0xCCE3E8, 0xDDD5EB)
        $0.window = UIColor(hex: 0x8C9CC6)
        $0.door = UIColor(hex: 0xA99BB8)
        $0.landmark = UIColor(hex: 0xE0E3F6)
        $0.landmarkRoof = UIColor(hex: 0xCED3EF)
        $0.land = UIColor(hex: 0xE6EBF6)
        $0.paving = UIColor(hex: 0xDCE2F0)
        $0.plaza = UIColor(hex: 0xE1E6F3)
        $0.footprint = UIColor(hex: 0xDCE2F0)
        $0.street = UIColor(hex: 0x9FB2D6)
        $0.road = UIColor(hex: 0x9FB2D6)
        $0.trunk = UIColor(hex: 0x93A8D0)
        $0.motorway = UIColor(hex: 0x889FCB)
        $0.path = UIColor(hex: 0xC6D0E4)
        $0.runway = UIColor(hex: 0xB0BDD8)
        $0.taxiway = UIColor(hex: 0xCBD4E7)
        green(&$0, grass: 0xB4DCCB, lawn: 0xA6D4C1, wood: 0x8CC4B2, garden: 0xC0E3D4, hedge: 0x78B6A3)
        water(&$0, deep: 0x86BFEA, shallow: 0xA4D2F2, shore: 0xD6EDFB)
        $0.palette.marking = (1, 1, 1)
        $0.palette.yellow = (0.92, 0.94, 1)
        $0.palette.airport = (0.87, 0.89, 0.94)
        $0.palette.edge = (0.60, 0.68, 0.83)
        $0.palette.hedge = (0.47, 0.71, 0.64)
        $0.palette.grey = (0.55, 0.61, 0.75)
    }

    /// Fin d'après-midi au sud : façades sable, toits pêche.
    static let sunny = day("soleil") {
        $0.ground = UIColor(hex: 0xFBF3E6)
        $0.fog = UIColor(hex: 0xF6E6D2)
        $0.sun = UIColor(hex: 0xFFE9C8)
        $0.sunStrength = 0.52
        $0.buildings = colors(0xF1E3CF, 0xEFDCCB, 0xF4EAD9, 0xEBDDD3)
        $0.roofs = colors(0xE9C6AC, 0xE2B8A0, 0xEFD8BC, 0xE3C4B6)
        $0.volumes = colors(0xECCFB7, 0xE6C3AE, 0xF0DDC5, 0xE6CCC0)
        $0.window = UIColor(hex: 0x9AAFC0)
        $0.landmark = UIColor(hex: 0xF2E2C8)
        $0.landmarkRoof = UIColor(hex: 0xE0B497)
        $0.land = UIColor(hex: 0xEFE3CF)
        $0.paving = UIColor(hex: 0xE6D8C1)
        $0.plaza = UIColor(hex: 0xEADDC8)
        $0.footprint = UIColor(hex: 0xE6D8C1)
        $0.street = UIColor(hex: 0xBDB3AB)
        $0.road = UIColor(hex: 0xBDB3AB)
        $0.trunk = UIColor(hex: 0xB4A89D)
        $0.motorway = UIColor(hex: 0xAA9C8F)
        $0.path = UIColor(hex: 0xF6EBD8)
        $0.runway = UIColor(hex: 0xD6CAB8)
        $0.taxiway = UIColor(hex: 0xE4D9C8)
        green(&$0, grass: 0xC3D69B, lawn: 0xB7CE8D, wood: 0x9DBC7B, garden: 0xCEDDAA, hedge: 0x8BAE6E)
        water(&$0, deep: 0x84C6D8, shallow: 0xA2D7E3, shore: 0xDDF1F2)
        $0.palette.marking = (1, 1, 1)
        $0.palette.yellow = (0.97, 0.94, 0.88)
        $0.palette.airport = (0.91, 0.86, 0.78)
        $0.palette.hedge = (0.55, 0.68, 0.43)
        $0.palette.grey = (0.72, 0.67, 0.60)
    }

    static func green(_ theme: inout MapTheme, grass: Int, lawn: Int, wood: Int, garden: Int, hedge: Int) {
        theme.grass = UIColor(hex: grass)
        theme.lawn = UIColor(hex: lawn)
        theme.greenspace = UIColor(hex: lawn)
        theme.wood = UIColor(hex: wood)
        theme.garden = UIColor(hex: garden)
        theme.pitch = UIColor(hex: garden)
        theme.pitchLine = .white
        theme.hedge = UIColor(hex: hedge)
        theme.materials = ["Leaf": hedge, "LeafTop": lawn, "LeafDark": darker(hedge), "Grass": grass, "Bark": 0xA98A70,
                           "Bloom": 0xE9B7C8, "BloomTop": 0xF6D5DF, "Petal": 0xF2B8C6, "Petal2": 0xF6DB8E,
                           "Unit": 0xD9DCE2, "UnitDark": 0xA3AAB8, "Wood": 0xC9A888, "Stone": 0xD8D6D0, "Water": 0x9AD3EE]
    }

    private static func darker(_ hex: Int) -> Int {
        [16, 8, 0].reduce(0) { $0 | ((((hex >> $1) & 0xFF) * 82 / 100) << $1) }
    }

    static func water(_ theme: inout MapTheme, deep: Int, shallow: Int, shore: Int) {
        theme.water = UIColor(hex: deep)
        theme.farWater = UIColor(hex: deep)
        theme.shallow = UIColor(hex: shallow)
        theme.shore = UIColor(hex: shore)
        theme.glint = .white
    }
}
