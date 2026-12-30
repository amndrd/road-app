import CoreLocation
import Observation

/// Lit la position de l'iPhone, seulement pendant que l'app est ouverte. Rien n'est enregistré ni envoyé.
@MainActor @Observable
final class LocationSource: NSObject, CLLocationManagerDelegate {
    enum Status: Equatable {
        case searching, ready, weak, lost, denied
        /// L'utilisateur a choisi une position approximative : inutilisable pour suivre une route.
        case approximate
    }

    private(set) var status = Status.searching
    @ObservationIgnored var onReading: ((GPSReading) -> Void)?
    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private var isWanted = false
    @ObservationIgnored private var last: GPSReading?
    @ObservationIgnored private var watch: Task<Void, Never>?

    override init() {
        super.init()
        manager.delegate = self
        manager.activityType = .automotiveNavigation
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.distanceFilter = kCLDistanceFilterNone
        manager.pausesLocationUpdatesAutomatically = false
    }

    func start() {
        isWanted = true
        update()
    }

    func stop() {
        isWanted = false
        watch?.cancel()
        watch = nil
        manager.stopUpdatingLocation()
    }

    private func update() {
        guard isWanted else { return }
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .denied, .restricted:
            manager.stopUpdatingLocation()
            set(.denied)
        default:
            guard manager.accuracyAuthorization == .fullAccuracy else {
                manager.stopUpdatingLocation()
                return set(.approximate)
            }
            if status == .denied || status == .approximate { set(.searching) }
            manager.startUpdatingLocation()
            startWatch()
        }
    }

    private func set(_ new: Status) { if status != new { status = new } }

    /// En roulant, plusieurs secondes sans mesure veulent dire que le signal est perdu.
    private func startWatch() {
        guard watch == nil else { return }
        watch = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, let last, status == .ready || status == .weak else { continue }
                if Date().timeIntervalSinceReferenceDate - last.time > 5, last.speed ?? 0 > 1 { set(.lost) }
            }
        }
    }

    private func receive(_ readings: [GPSReading]) {
        guard isWanted else { return }
        for reading in readings {
            // Au démarrage, l'iPhone redonne parfois une vieille position.
            guard Date().timeIntervalSinceReferenceDate - reading.time < 10, reading.accuracy > 0 else { continue }
            guard reading.accuracy <= LiveDrive.worstAccuracy else {
                if last != nil { set(.weak) }
                continue
            }
            last = reading
            set(.ready)
            onReading?(reading)
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in update() }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let readings = locations.map { place in
            GPSReading(time: place.timestamp.timeIntervalSinceReferenceDate, coordinate: place.coordinate,
                       accuracy: place.horizontalAccuracy,
                       course: place.course >= 0 && place.courseAccuracy >= 0 && place.courseAccuracy < 60 ? place.course : nil,
                       speed: place.speed >= 0 ? place.speed : nil)
        }
        Task { @MainActor in receive(readings) }
    }

    /// Une erreur passagère est normale en intérieur : l'iPhone continue de chercher.
    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {}
}
