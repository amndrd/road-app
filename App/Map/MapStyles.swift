import UIKit

/// Styles de carte au choix, chacun en version de jour et de nuit.
enum MapLook: String, CaseIterable, Identifiable {
    case signature, classic, minimal, paper

    var id: Self { self }

    var title: String {
        switch self {
        case .signature: "Signature"
        case .classic: "Classique"
        case .minimal: "Minimal"
        case .paper: "Maquette"
        }
    }

    var summary: String {
        switch self {
        case .signature: "Les couleurs de l'app : pastel le jour, bleu nuit le soir."
        case .classic: "Les repères habituels : grands axes jaunes, parcs verts, eau bleue."
        case .minimal: "Des gris très doux, et une seule couleur vive : l'itinéraire."
        case .paper: "Papier et bois clair le jour, sous une lampe la nuit."
        }
    }

    func theme(isDay: Bool) -> MapTheme {
        switch self {
        case .signature: isDay ? .mist : .night
        case .classic: isDay ? .classicDay : .classicNight
        case .minimal: isDay ? .minimalDay : .minimalNight
        case .paper: isDay ? .paperDay : .paperNight
        }
    }
}

extension MapTheme {
    /// Ce que les versions de nuit des styles partagent. Le style Signature garde ses propres réglages.
    private static func evening(_ name: String, _ adjust: (inout MapTheme) -> Void) -> MapTheme {
        var theme = MapTheme()
        theme.name = name
        adjust(&theme)
        theme.keepOwnColors()
        return theme
    }

    /// Classique, de jour : routes blanches, grands axes jaunes, parcs verts, eau bleue.
    static let classicDay = day("classique") {
        $0.ground = UIColor(hex: 0xF7F8FA)
        $0.fog = UIColor(hex: 0xE3EBF3)
        $0.buildings = colors(0xE4E1DB, 0xDADDE2, 0xE8DFD3, 0xDEDBDD)
        $0.roofs = colors(0xF0EEE9, 0xE8EBEF, 0xF2EBE1, 0xECE9EB)
        $0.volumes = colors(0xEAE7E2, 0xE1E4E9, 0xEDE5DA, 0xE5E2E4)
        $0.window = UIColor(hex: 0x9FB0C4)
        $0.door = UIColor(hex: 0xB59F88)
        $0.landmark = UIColor(hex: 0xEDE6DA)
        $0.landmarkRoof = UIColor(hex: 0xE6DCCB)
        $0.land = UIColor(hex: 0xDDE1E7)
        $0.paving = UIColor(hex: 0xD2D7DE)
        $0.plaza = UIColor(hex: 0xD6DAE1)
        $0.footprint = UIColor(hex: 0xD2D7DE)
        $0.street = UIColor(hex: 0xF3F5F8)
        $0.road = UIColor(hex: 0xF3F5F8)
        $0.trunk = UIColor(hex: 0xFAE6AE)
        $0.motorway = UIColor(hex: 0xF6D272)
        $0.path = UIColor(hex: 0xEEF0F3)
        $0.runway = UIColor(hex: 0xC3CAD4)
        $0.taxiway = UIColor(hex: 0xD2D7DE)
        $0.border = UIColor(hex: 0x8F98A8)
        green(&$0, grass: 0xBFE3B4, lawn: 0xB2DCA6, wood: 0x9CCF93, garden: 0xC9E8BF, hedge: 0x7FB877)
        water(&$0, deep: 0x93CDF2, shallow: 0xAEDBF7, shore: 0xDDF1FD)
        $0.palette.marking = (0.60, 0.65, 0.74)
        $0.palette.hasGreyMarkings = true
        $0.palette.yellow = (0.965, 0.824, 0.447)
        $0.palette.airportSource = (0.812, 0.875, 0.953)
        $0.palette.airport = (0.86, 0.88, 0.91)
        $0.palette.hedge = (0.5, 0.72, 0.47)
        $0.palette.grey = (0.6, 0.64, 0.7)
        $0.palette.edge = (0.87, 0.89, 0.92)
    }

    /// Classique, de nuit : gris ardoise, grands axes ambrés.
    static let classicNight = evening("classique-nuit") {
        $0.ambient = UIColor(hex: 0xE4EAF4)
        $0.sun = UIColor(hex: 0xFFF1E0)
        $0.ground = UIColor(hex: 0x1C222C)
        $0.fog = UIColor(hex: 0x232B37)
        $0.buildings = colors(0x4A5362, 0x434F60, 0x534F55, 0x494A58)
        $0.roofs = colors(0x5D6778, 0x566579, 0x67626A, 0x5C5E6E)
        $0.volumes = colors(0x586171, 0x515F72, 0x615D64, 0x575968)
        $0.window = UIColor(hex: 0x2B3442)
        $0.door = UIColor(hex: 0xE8C48E)
        $0.landmark = UIColor(hex: 0x5B6474)
        $0.landmarkRoof = UIColor(hex: 0x727C8E)
        $0.land = UIColor(hex: 0x262E3A)
        $0.paving = UIColor(hex: 0x303947)
        $0.plaza = UIColor(hex: 0x343D4B)
        $0.footprint = UIColor(hex: 0x3A4454)
        $0.street = UIColor(hex: 0x55617A)
        $0.road = UIColor(hex: 0x4C576B)
        $0.trunk = UIColor(hex: 0x7A6A45)
        $0.motorway = UIColor(hex: 0x94793F)
        $0.path = UIColor(hex: 0x465064)
        $0.runway = UIColor(hex: 0x4B5568)
        $0.taxiway = UIColor(hex: 0x3B4453)
        $0.route = UIColor(hex: 0x5EA8FF)
        $0.routeFlat = UIColor(hex: 0x4A97F5)
        $0.routeEdge = UIColor(hex: 0x173A66)
        $0.travelled = UIColor(hex: 0x8D95A3)
        $0.currentStreet = UIColor(hex: 0x2F6FC4)
        $0.turnBubble = UIColor(hex: 0x9CC8FF)
        $0.turnBubbleText = UIColor(hex: 0x14263D)
        $0.puck = UIColor(hex: 0x2F6FD8)
        $0.parkText = UIColor(hex: 0x9CC79B)
        $0.placeText = UIColor(hex: 0xE6EAF1)
        $0.countryText = UIColor(hex: 0xA5AFBF)
        $0.border = UIColor(hex: 0x7F8A9C)
        $0.glow = UIColor(hex: 0x8FC2FF)
        $0.control = UIColor(hex: 0x1F2631)
        $0.onAccent = UIColor(hex: 0x0F2136)
        $0.stand = UIColor(hex: 0x36404F)
        $0.sideStreet = UIColor(hex: 0x2B3442)
        $0.sideStreetEdge = UIColor(hex: 0x68748A)
        $0.sideStreetText = UIColor(hex: 0xDDE3EC)
        $0.hillShadow = UIColor(hex: 0x10151C)
        $0.hillLight = UIColor(hex: 0x5F7A66)
        $0.hillAccent = UIColor(hex: 0x1E2A28)
        green(&$0, grass: 0x2F5441, lawn: 0x2A4D3B, wood: 0x244435, garden: 0x38604A, hedge: 0x4C8160)
        water(&$0, deep: 0x1D4468, shallow: 0x275781, shore: 0x5E96C2)
        $0.glint = UIColor(hex: 0x8FBCE0)
        $0.palette.marking = (0.72, 0.76, 0.83)
        $0.palette.yellow = (0.72, 0.62, 0.4)
        $0.palette.airportSource = (0.047, 0.145, 0.251)
        $0.palette.airport = (0.19, 0.225, 0.28)
        $0.palette.hedge = (0.22, 0.42, 0.31)
        $0.palette.foliage = (0.42, 0.82, 0.6)
        $0.palette.grey = (0.22, 0.25, 0.31)
        $0.materials["LeafTop"] = 0x64A077
        $0.materials["Bark"] = 0x7D6655
        $0.materials["Bloom"] = 0xB98BA3
        $0.materials["BloomTop"] = 0xD3AABD
        $0.materials["Petal"] = 0xCF9BB2
        $0.materials["Petal2"] = 0xD8C083
        $0.materials["Unit"] = 0x7F899A
        $0.materials["UnitDark"] = 0x4B5565
        $0.materials["Wood"] = 0x8E7866
        $0.materials["Stone"] = 0x8A93A3
        $0.materials["Water"] = 0x4E93C4
    }

    /// Minimal, de jour : blancs et gris doux, une seule couleur vive, l'itinéraire.
    static let minimalDay = day("minimal") {
        $0.ground = UIColor(hex: 0xFAFAF9)
        $0.fog = UIColor(hex: 0xF0F0EF)
        $0.buildings = colors(0xE9E9E8, 0xE4E4E4, 0xECEBEA, 0xE6E6E7)
        $0.roofs = colors(0xF8F8F7, 0xF3F3F3, 0xFAF9F8, 0xF5F5F6)
        $0.volumes = colors(0xF1F1F0, 0xECECEC, 0xF3F2F1, 0xEEEEEF)
        $0.window = UIColor(hex: 0xC6C8CC)
        $0.door = UIColor(hex: 0xBDBDBE)
        $0.landmark = UIColor(hex: 0xEDEDEC)
        $0.landmarkRoof = UIColor(hex: 0xDEDEDD)
        $0.land = UIColor(hex: 0xF1F1F0)
        $0.paving = UIColor(hex: 0xE9E9E8)
        $0.plaza = UIColor(hex: 0xECECEB)
        $0.footprint = UIColor(hex: 0xE9E9E8)
        $0.street = UIColor(hex: 0xCFD1D5)
        $0.road = UIColor(hex: 0xD2D4D8)
        $0.trunk = UIColor(hex: 0xC4C7CC)
        $0.motorway = UIColor(hex: 0xBABDC4)
        $0.path = UIColor(hex: 0xE2E3E4)
        $0.runway = UIColor(hex: 0xD5D7DA)
        $0.taxiway = UIColor(hex: 0xE0E1E3)
        $0.border = UIColor(hex: 0x9B9EA5)
        $0.travelled = UIColor(hex: 0xB4B7BD)
        $0.parkText = UIColor(hex: 0x7C8B80)
        $0.placeText = UIColor(hex: 0x33363C)
        $0.countryText = UIColor(hex: 0x7D8189)
        $0.controlText = UIColor(hex: 0x26282C)
        $0.sideStreetText = UIColor(hex: 0x4A4D54)
        $0.glow = UIColor(hex: 0x7DB2FA)
        $0.stand = UIColor(hex: 0xC4C7CC)
        green(&$0, grass: 0xE0E8E0, lawn: 0xDAE4DB, wood: 0xBFCFC3, garden: 0xE4EBE4, hedge: 0xB7C6BA)
        water(&$0, deep: 0xD3DFE8, shallow: 0xDDE7EE, shore: 0xEFF4F7)
        $0.palette.marking = (1, 1, 1)
        $0.palette.yellow = (0.96, 0.96, 0.96)
        $0.palette.airportSource = (0.969, 0.957, 0.910)
        $0.palette.airport = (0.925, 0.925, 0.925)
        $0.palette.hedge = (0.76, 0.81, 0.77)
        $0.palette.grey = (0.68, 0.69, 0.71)
        $0.palette.edge = (0.8, 0.81, 0.83)
        $0.materials["LeafTop"] = 0xCBD7CD
        $0.materials["Bark"] = 0xC3BDB7
        $0.materials["Bloom"] = 0xDAD3D6
        $0.materials["BloomTop"] = 0xE8E3E5
        $0.materials["Petal"] = 0xDDD5D8
        $0.materials["Petal2"] = 0xE8E4D8
        $0.materials["Unit"] = 0xDCDDDF
        $0.materials["UnitDark"] = 0xB4B7BC
        $0.materials["Wood"] = 0xD2CDC7
        $0.materials["Stone"] = 0xDADBDC
        $0.materials["Water"] = 0xD3E2EC
    }

    /// Minimal, de nuit : graphite, une seule couleur vive.
    static let minimalNight = evening("minimal-nuit") {
        $0.ambient = UIColor(hex: 0xF0F2F6)
        $0.sun = UIColor(hex: 0xFFFFFF)
        $0.ground = UIColor(hex: 0x141517)
        $0.fog = UIColor(hex: 0x1B1C1F)
        $0.buildings = colors(0x37393D, 0x323438, 0x3B3C40, 0x35363B)
        $0.roofs = colors(0x46494E, 0x414449, 0x4B4C51, 0x44464B)
        $0.volumes = colors(0x414449, 0x3C3F44, 0x46474C, 0x3F4146)
        $0.window = UIColor(hex: 0x222427)
        $0.door = UIColor(hex: 0x6B6E74)
        $0.landmark = UIColor(hex: 0x44474C)
        $0.landmarkRoof = UIColor(hex: 0x575A60)
        $0.land = UIColor(hex: 0x1D1E21)
        $0.paving = UIColor(hex: 0x27292C)
        $0.plaza = UIColor(hex: 0x2A2C30)
        $0.footprint = UIColor(hex: 0x303236)
        $0.street = UIColor(hex: 0x4A4D53)
        $0.road = UIColor(hex: 0x43464C)
        $0.trunk = UIColor(hex: 0x53565D)
        $0.motorway = UIColor(hex: 0x5F636B)
        $0.path = UIColor(hex: 0x36383D)
        $0.runway = UIColor(hex: 0x3D4045)
        $0.taxiway = UIColor(hex: 0x303236)
        $0.route = UIColor(hex: 0x5CA6FF)
        $0.routeFlat = UIColor(hex: 0x4A98F8)
        $0.routeEdge = UIColor(hex: 0x12325C)
        $0.travelled = UIColor(hex: 0x7B7F87)
        $0.currentStreet = UIColor(hex: 0x2D6BC0)
        $0.turnBubble = UIColor(hex: 0xE8EBF0)
        $0.turnBubbleText = UIColor(hex: 0x1B1D21)
        $0.puck = UIColor(hex: 0x2F72E0)
        $0.parkText = UIColor(hex: 0x93A296)
        $0.placeText = UIColor(hex: 0xE9EAED)
        $0.countryText = UIColor(hex: 0xA0A3AA)
        $0.border = UIColor(hex: 0x74787F)
        $0.glow = UIColor(hex: 0x86BBFF)
        $0.control = UIColor(hex: 0x1E1F22)
        $0.onAccent = UIColor(hex: 0x0D1F36)
        $0.stand = UIColor(hex: 0x34363B)
        $0.sideStreet = UIColor(hex: 0x27292D)
        $0.sideStreetEdge = UIColor(hex: 0x5C5F66)
        $0.sideStreetText = UIColor(hex: 0xE0E2E6)
        $0.hillShadow = UIColor(hex: 0x0C0D0E)
        $0.hillLight = UIColor(hex: 0x5A5E5C)
        $0.hillAccent = UIColor(hex: 0x1A1C1C)
        green(&$0, grass: 0x2A302D, lawn: 0x272D2A, wood: 0x1C2320, garden: 0x2F3632, hedge: 0x434C46)
        water(&$0, deep: 0x1C2A38, shallow: 0x24364A, shore: 0x52687E)
        $0.glint = UIColor(hex: 0x7F95AA)
        $0.palette.marking = (0.66, 0.68, 0.71)
        $0.palette.yellow = (0.6, 0.61, 0.64)
        $0.palette.airportSource = (0.051, 0.090, 0.173)
        $0.palette.airport = (0.15, 0.157, 0.17)
        $0.palette.hedge = (0.24, 0.275, 0.25)
        $0.palette.foliage = (0.72, 0.84, 0.77)
        $0.palette.grey = (0.21, 0.215, 0.23)
        $0.materials["LeafTop"] = 0x56605A
        $0.materials["Bark"] = 0x55514D
        $0.materials["Bloom"] = 0x6E676B
        $0.materials["BloomTop"] = 0x827B7F
        $0.materials["Petal"] = 0x7D7579
        $0.materials["Petal2"] = 0x86806F
        $0.materials["Unit"] = 0x6A6D73
        $0.materials["UnitDark"] = 0x3F4247
        $0.materials["Wood"] = 0x625D57
        $0.materials["Stone"] = 0x6D7076
        $0.materials["Water"] = 0x3B5670
    }

    /// Maquette, de jour : papier blanc et kraft sur un plateau de bois clair.
    static let paperDay = day("maquette") {
        $0.sun = UIColor(hex: 0xFFEFD6)
        $0.sunStrength = 0.55
        $0.ground = UIColor(hex: 0xFAF4EA)
        $0.fog = UIColor(hex: 0xF3E9DA)
        $0.buildings = colors(0xF1E9DC, 0xE4D3BB, 0xF4EEE4, 0xE9DDCB)
        $0.roofs = colors(0xFBF6ED, 0xE9D6BB, 0xFDFAF4, 0xD9BE9C)
        $0.volumes = colors(0xF5EEE2, 0xE6D4BB, 0xF8F3EA, 0xE0CBAF)
        $0.window = UIColor(hex: 0xB7A288)
        $0.door = UIColor(hex: 0xA27C57)
        $0.landmark = UIColor(hex: 0xE3CBA8)
        $0.landmarkRoof = UIColor(hex: 0xCDA97E)
        $0.land = UIColor(hex: 0xEADCC6)
        $0.paving = UIColor(hex: 0xE1D0B6)
        $0.plaza = UIColor(hex: 0xE5D6BE)
        $0.footprint = UIColor(hex: 0xE1D0B6)
        $0.street = UIColor(hex: 0xC4AE92)
        $0.road = UIColor(hex: 0xC8B398)
        $0.trunk = UIColor(hex: 0xB89F80)
        $0.motorway = UIColor(hex: 0xAE9372)
        $0.path = UIColor(hex: 0xD8C5A8)
        $0.runway = UIColor(hex: 0xC9B79E)
        $0.taxiway = UIColor(hex: 0xD9C9B1)
        $0.border = UIColor(hex: 0x9C8668)
        $0.route = UIColor(hex: 0xD9602F)
        $0.routeFlat = UIColor(hex: 0xD9602F)
        $0.routeEdge = UIColor(hex: 0x9C3F1A)
        $0.travelled = UIColor(hex: 0xA79B8C)
        $0.currentStreet = UIColor(hex: 0xB84E24)
        $0.turnBubble = UIColor(hex: 0xA9441D)
        $0.puck = UIColor(hex: 0xD0562A)
        $0.parkText = UIColor(hex: 0x66763F)
        $0.placeText = UIColor(hex: 0x43342A)
        $0.countryText = UIColor(hex: 0x84705B)
        $0.controlText = UIColor(hex: 0x4A382B)
        $0.sideStreetEdge = UIColor(hex: 0xD8C8B0)
        $0.sideStreetText = UIColor(hex: 0x57463A)
        $0.glow = UIColor(hex: 0xF5A878)
        $0.stand = UIColor(hex: 0xD6B98F)
        green(&$0, grass: 0xCDD0A4, lawn: 0xC4C997, wood: 0xA0AA74, garden: 0xD6D8B2, hedge: 0x98A56E)
        water(&$0, deep: 0xA9C6C9, shallow: 0xBFD6D7, shore: 0xE4EEEC)
        $0.palette.marking = (0.99, 0.96, 0.91)
        $0.palette.yellow = (0.95, 0.89, 0.8)
        $0.palette.airportSource = (0.996, 0.851, 0.702)
        $0.palette.airport = (0.9, 0.84, 0.75)
        $0.palette.hedge = (0.6, 0.65, 0.43)
        $0.palette.grey = (0.68, 0.6, 0.5)
        $0.palette.edge = (0.77, 0.68, 0.57)
        $0.materials["LeafTop"] = 0xB4BC86
        $0.materials["Bark"] = 0xA47F5C
        $0.materials["Bloom"] = 0xDDA98F
        $0.materials["BloomTop"] = 0xEBC6B1
        $0.materials["Petal"] = 0xE2AE95
        $0.materials["Petal2"] = 0xEBD29B
        $0.materials["Unit"] = 0xEFE6D8
        $0.materials["UnitDark"] = 0xBFA98C
        $0.materials["Wood"] = 0xC79F72
        $0.materials["Stone"] = 0xE4D9C8
        $0.materials["Water"] = 0xB4D0D2
    }

    /// Maquette, de nuit : le même plateau sous une lampe, bois sombre et papier ambré.
    static let paperNight = evening("maquette-nuit") {
        $0.ambient = UIColor(hex: 0xFFE6C8)
        $0.ambientStrength = 0.58
        $0.sun = UIColor(hex: 0xFFD9A8)
        $0.sunStrength = 0.5
        $0.ground = UIColor(hex: 0x241A14)
        $0.fog = UIColor(hex: 0x32251C)
        $0.buildings = colors(0x8A735B, 0x745B45, 0x947F68, 0x7F6750)
        $0.roofs = colors(0xA68C70, 0x8A6D52, 0xB09980, 0x966F4E)
        $0.volumes = colors(0x9A8167, 0x806650, 0xA48D75, 0x8B6B50)
        $0.window = UIColor(hex: 0x4A3626)
        $0.door = UIColor(hex: 0xFFCB85)
        $0.landmark = UIColor(hex: 0x9A7A58)
        $0.landmarkRoof = UIColor(hex: 0xB28D64)
        $0.land = UIColor(hex: 0x3A2B21)
        $0.paving = UIColor(hex: 0x4A382B)
        $0.plaza = UIColor(hex: 0x503D2F)
        $0.footprint = UIColor(hex: 0x594535)
        $0.street = UIColor(hex: 0x7A6350)
        $0.road = UIColor(hex: 0x6E5846)
        $0.trunk = UIColor(hex: 0x86694C)
        $0.motorway = UIColor(hex: 0x967350)
        $0.path = UIColor(hex: 0x66523F)
        $0.runway = UIColor(hex: 0x6B5745)
        $0.taxiway = UIColor(hex: 0x544333)
        $0.route = UIColor(hex: 0xFFA45C)
        $0.routeFlat = UIColor(hex: 0xF58A3C)
        $0.routeEdge = UIColor(hex: 0x5E2A10)
        $0.travelled = UIColor(hex: 0xA39584)
        $0.currentStreet = UIColor(hex: 0xB3571F)
        $0.turnBubble = UIColor(hex: 0xFFD3A6)
        $0.turnBubbleText = UIColor(hex: 0x3B2212)
        $0.puck = UIColor(hex: 0xCF5F22)
        $0.parkText = UIColor(hex: 0xC3C68C)
        $0.placeText = UIColor(hex: 0xF6E9D8)
        $0.countryText = UIColor(hex: 0xC5AE95)
        $0.border = UIColor(hex: 0xA68C70)
        $0.glow = UIColor(hex: 0xFFC48A)
        $0.control = UIColor(hex: 0x2C2018)
        $0.onAccent = UIColor(hex: 0x3A1E0B)
        $0.stand = UIColor(hex: 0x5E4735)
        $0.sideStreet = UIColor(hex: 0x453427)
        $0.sideStreetEdge = UIColor(hex: 0x8D745B)
        $0.sideStreetText = UIColor(hex: 0xF1E2CF)
        $0.hillShadow = UIColor(hex: 0x1B120C)
        $0.hillLight = UIColor(hex: 0x8E8455)
        $0.hillAccent = UIColor(hex: 0x33281B)
        green(&$0, grass: 0x5B5C38, lawn: 0x535533, wood: 0x3A3E24, garden: 0x656640, hedge: 0x7F8350)
        water(&$0, deep: 0x2F4A50, shallow: 0x3C5C62, shore: 0x7FA09F)
        $0.glint = UIColor(hex: 0xA9C4C0)
        $0.palette.marking = (0.86, 0.76, 0.62)
        $0.palette.yellow = (0.8, 0.66, 0.46)
        $0.palette.airportSource = (0.239, 0.090, 0.031)
        $0.palette.airport = (0.28, 0.215, 0.16)
        $0.palette.hedge = (0.4, 0.41, 0.25)
        $0.palette.foliage = (0.86, 0.88, 0.52)
        $0.palette.grey = (0.34, 0.26, 0.19)
        $0.materials["LeafTop"] = 0x989A60
        $0.materials["Bark"] = 0x6E4F36
        $0.materials["Bloom"] = 0xB67C62
        $0.materials["BloomTop"] = 0xCD9A7F
        $0.materials["Petal"] = 0xC68E74
        $0.materials["Petal2"] = 0xD2B071
        $0.materials["Unit"] = 0xA8937A
        $0.materials["UnitDark"] = 0x5F4B39
        $0.materials["Wood"] = 0x8E6845
        $0.materials["Stone"] = 0x9C8A75
        $0.materials["Water"] = 0x57797B
    }
}
