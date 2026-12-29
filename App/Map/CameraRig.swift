import CoreLocation
import Foundation

/// Point de vue et passage entre la carte à plat et la vue 3D. Ne dépend pas de Mapbox, donc testable.
struct CameraRig {
    struct View: Equatable {
        var center: CLLocationCoordinate2D
        var zoom: Double
        var bearing: Double
        var pitch: Double

        static func == (a: View, b: View) -> Bool {
            a.center.latitude == b.center.latitude && a.center.longitude == b.center.longitude
                && a.zoom == b.zoom && a.bearing == b.bearing && a.pitch == b.pitch
        }
    }

    static let flatZoom = 15.9
    static let driveZoom = 18.0
    static let drivePitch = 60.0
    static let zoomRange = -1.6...3.0
    private static let morphDuration = 1.5
    private static let returnDuration = 0.7

    /// Vrai si l'on veut la 3D ; `blend` rejoint cette valeur progressivement.
    var is3D = true
    /// 0 = carte à plat, 1 = vue 3D.
    var blend = 1.0
    var isFollowing = true
    /// Recul demandé par pincement pendant le suivi, en niveaux de zoom.
    var zoomOut = 0.0
    private var origin: View?
    private var returnProgress = 1.0

    var isMoving: Bool { blend != (is3D ? 1 : 0) || returnProgress < 1 }

    /// Reprend le suivi en partant en douceur de la vue actuelle.
    mutating func recenter(from view: View) {
        origin = view
        returnProgress = 0
        isFollowing = true
        zoomOut = 0
    }

    mutating func advance(by dt: TimeInterval) {
        let step = dt / Self.morphDuration
        blend = is3D ? min(blend + step, 1) : max(blend - step, 0)
        returnProgress = min(returnProgress + dt / Self.returnDuration, 1)
    }

    func view(behind car: CLLocationCoordinate2D, bearing: Double) -> View {
        let tilt = Self.ease(blend, from: 0.15, to: 1)
        let target = View(center: car,
                          zoom: Self.flatZoom + (Self.driveZoom - Self.flatZoom) * tilt - zoomOut,
                          bearing: bearing,
                          // En reculant, la caméra se redresse pour montrer le quartier.
                          pitch: (Self.drivePitch - max(zoomOut, 0) * 6) * tilt)
        guard let origin, returnProgress < 1 else { return target }
        let t = Self.ease(returnProgress, from: 0, to: 1)
        func mix(_ a: Double, _ b: Double) -> Double { a + (b - a) * t }
        return View(center: .init(latitude: mix(origin.center.latitude, car.latitude),
                                  longitude: mix(origin.center.longitude, car.longitude)),
                    zoom: mix(origin.zoom, target.zoom),
                    bearing: Angle.normalized(origin.bearing + Angle.delta(from: origin.bearing, to: bearing) * t),
                    pitch: mix(origin.pitch, target.pitch))
    }

    /// Les immeubles sortent du sol en premier, pendant que la caméra s'incline.
    var buildingRise: Double { Self.ease(blend, from: 0.05, to: 0.8) }
    var buildingOpacity: Double { Self.ease(blend, from: 0, to: 0.15) }
    /// La flèche plate laisse ensuite sa place à la voiture.
    var carPresence: Double { Self.ease(blend, from: 0.65, to: 0.85) }

    private static func ease(_ x: Double, from a: Double, to b: Double) -> Double {
        let t = min(max((x - a) / (b - a), 0), 1)
        return t * t * (3 - 2 * t)
    }
}
