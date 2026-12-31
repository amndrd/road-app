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
    /// De tout près à un pays et ses voisins (environ 900 km de large).
    static let zoomLimits = 4.4...20.5
    private static let closest = -1.6
    private static let morphDuration = 1.5
    static let maximumPitch = 72.0

    /// Vrai si l'on veut la 3D ; `blend` rejoint cette valeur progressivement.
    var is3D = true
    /// 0 = carte à plat, 1 = vue 3D.
    var blend = 1.0
    var isFollowing = true
    /// Recul demandé par pincement pendant le suivi, en niveaux de zoom.
    var zoomOut = 0.0
    /// Rotation et inclinaison ajoutées à deux doigts pendant le suivi, en degrés.
    var turn = 0.0
    var lean = 0.0
    private var origin: View?
    private var returnDuration = 0.7
    private var returnDip = 0.0
    private var returnProgress = 1.0

    var isMoving: Bool { blend != (is3D ? 1 : 0) || returnProgress < 1 }

    /// Vrai si l'utilisateur regarde ailleurs que droit devant la voiture.
    var isTurned: Bool { abs(turn) > 10 || abs(lean) > 8 }

    /// Reprend le suivi en partant en douceur de la vue actuelle.
    mutating func recenter(from view: View, to car: CLLocationCoordinate2D) {
        origin = view
        returnProgress = 0
        isFollowing = true
        zoomOut = 0
        turn = 0
        lean = 0
        // De loin, on recule pour survoler le trajet au lieu de foncer au ras du sol.
        let tile = 40_075_016 * cos(car.latitude * .pi / 180) / 512
        let screen = 800 * tile / pow(2, min(view.zoom, Self.driveZoom))
        let away = hypot((view.center.latitude - car.latitude) * 111_320,
                         (view.center.longitude - car.longitude) * 111_320 * cos(car.latitude * .pi / 180)) / screen
        returnDip = min(max(log2(max(away, 0.01) / 1.5), 0), 10)
        returnDuration = 0.7 + min(away, 1) * 0.3 + returnDip * 0.18
            + max(Self.driveZoom - view.zoom - 3, 0) * 0.13
    }

    /// Deux doigts pendant le suivi : la caméra tourne autour de la voiture sans la quitter.
    mutating func adjust(by step: MapGesture.Step) {
        zoomOut = allowed(zoomOut - step.zoom)
        turn = Angle.delta(from: 0, to: turn - step.rotation)
        if is3D { lean = min(max(lean + step.tilt, -Self.drivePitch), Self.maximumPitch - Self.drivePitch) }
    }

    func allowed(_ zoomOut: Double) -> Double {
        min(max(zoomOut, Self.closest), (is3D ? Self.driveZoom : Self.flatZoom) - Self.zoomLimits.lowerBound)
    }

    /// De loin, l'inclinaison n'apporte plus rien : la vue se remet peu à peu à plat.
    static func steepest(at zoom: Double) -> Double { maximumPitch * ease(zoom, from: 8, to: 13.5) }

    /// Mode suivi, mais trop loin pour conduire.
    var isFar: Bool { zoomOut > 3.5 }

    mutating func advance(by dt: TimeInterval) {
        let step = dt / Self.morphDuration
        blend = is3D ? min(blend + step, 1) : max(blend - step, 0)
        returnProgress = min(returnProgress + dt / returnDuration, 1)
    }

    func view(behind car: CLLocationCoordinate2D, bearing: Double) -> View {
        let tilt = Self.ease(blend, from: 0.15, to: 1)
        let height = max(Self.flatZoom + (Self.driveZoom - Self.flatZoom) * tilt - zoomOut, Self.zoomLimits.lowerBound)
        let target = View(center: car,
                          zoom: height,
                          bearing: Angle.normalized(bearing + turn),
                          // En reculant, la caméra se redresse pour montrer le quartier.
                          pitch: min(max(Self.drivePitch + lean - max(zoomOut, 0) * 6, 0), Self.steepest(at: height)) * tilt)
        guard let origin, returnProgress < 1 else { return target }
        let t = Self.ease(returnProgress, from: 0, to: 1)
        func mix(_ a: Double, _ b: Double) -> Double { a + (b - a) * t }
        let zoom = mix(origin.zoom, target.zoom) - returnDip * 4 * t * (1 - t)
        // Écart restant, mesuré à l'écran : sans cela, la carte accélère à mesure que le zoom augmente.
        let left = (1 - t) * min(pow(2, origin.zoom - zoom), 1)
        return View(center: .init(latitude: car.latitude + (origin.center.latitude - car.latitude) * left,
                                  longitude: car.longitude + (origin.center.longitude - car.longitude) * left),
                    zoom: zoom,
                    bearing: Angle.normalized(origin.bearing + Angle.delta(from: origin.bearing, to: target.bearing) * t),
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
