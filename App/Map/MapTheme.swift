import MapboxMaps
import UIKit

/// Point de vue de la caméra. En ville, elle est plus haute pour que les immeubles ne cachent pas la route.
struct CameraPreset {
    let zoom: Double
    let pitch: Double
    /// Le relief déforme le bord des routes : on ne le garde que là où le paysage le justifie.
    let showsTerrain: Bool

    static let city = CameraPreset(zoom: 19.6, pitch: 68, showsTerrain: false)
    static let open = CameraPreset(zoom: 19.6, pitch: 80, showsTerrain: true)

    /// En reculant, la caméra se redresse pour montrer le quartier.
    func pitch(zoomOut: Double) -> Double {
        pitch + (45 - pitch) * min(max(zoomOut / DriveController.maxZoomOut, 0), 1)
    }
}

/// Apparence de la carte : tout est neutre, seul l'itinéraire est en couleur.
struct MapTheme: Equatable {
    let isDay: Bool

    static let accent = UIColor(red: 0.16, green: 0.42, blue: 1, alpha: 1)

    var carEmission: Double { isDay ? 0.1 : 0.5 }
    var glowOpacity: Double { isDay ? 0.18 : 0.4 }
    var fog: UIColor { Self.color(isDay ? 0xE9ECF0 : 0x11151D) }
    var sky: UIColor { Self.color(isDay ? 0xD5DCE6 : 0x0B0E14) }

    var style: MapStyle {
        .standard(
            lightPreset: isDay ? .day : .dusk,
            showPointOfInterestLabels: false,
            showTransitLabels: false,
            showPlaceLabels: false,
            showRoadLabels: false,
            showPedestrianRoads: false,
            colorBuildings: hex(isDay ? 0xF4F5F7 : 0x8A97B4),
            colorCommercial: hex(isDay ? 0xDDE0E5 : 0x3E4656),
            colorEducation: hex(isDay ? 0xDDE0E5 : 0x3E4656),
            colorGreenspace: hex(isDay ? 0xD0D6D3 : 0x36424C),
            colorHdRoads: hex(isDay ? 0xB4BAC4 : 0x566075),
            colorIndustrial: hex(isDay ? 0xDDE0E5 : 0x3E4656),
            colorLand: hex(isDay ? 0xDDE0E5 : 0x3E4656),
            colorMedical: hex(isDay ? 0xDDE0E5 : 0x3E4656),
            colorMotorways: hex(isDay ? 0x8F98A6 : 0x66718A),
            colorRoads: hex(isDay ? 0x98A0AD : 0x5E6980),
            colorTrunks: hex(isDay ? 0x8F98A6 : 0x66718A),
            colorWater: hex(isDay ? 0xBCC8D6 : 0x3A4658),
            roadsBrightness: 0.4,
            showAdminBoundaries: false,
            showHdRoads: true,
            showLandmarkIconLabels: false,
            showLandmarkIcons: false
        )
    }

    private func hex(_ value: UInt32) -> StyleColor { StyleColor(Self.color(value)) }

    private static func color(_ value: UInt32) -> UIColor {
        UIColor(red: CGFloat(value >> 16 & 0xFF) / 255,
                green: CGFloat(value >> 8 & 0xFF) / 255,
                blue: CGFloat(value & 0xFF) / 255,
                alpha: 1)
    }
}
