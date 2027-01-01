import CoreLocation
import Observation

/// Apparence de l'app : claire, sombre, ou selon le soleil.
@MainActor @Observable
final class Appearance {
    enum Mode: String, CaseIterable, Identifiable {
        case automatic, light, dark

        var id: Self { self }
        var title: String {
            switch self {
            case .automatic: "Automatique"
            case .light: "Clair"
            case .dark: "Sombre"
            }
        }
    }

    static let shared = Appearance()
    private static let key = "appearance", lookKey = "map-look", detailKey = "map-detail"

    var mode: Mode {
        didSet {
            store.set(mode.rawValue, forKey: Self.key)
            update()
        }
    }
    var look: MapLook {
        didSet {
            store.set(look.rawValue, forKey: Self.lookKey)
            update()
        }
    }
    var detail: MapDetail {
        didSet { store.set(detail.rawValue, forKey: Self.detailKey) }
    }
    private(set) var theme = MapTheme.night
    /// Thème de la carte visible : il suit `theme` avec quelques instants de retard, le temps que la nouvelle carte soit prête.
    var onScreen: MapTheme?
    /// Dernière position reçue, gardée en mémoire vive seulement.
    @ObservationIgnored var place: CLLocationCoordinate2D? {
        didSet { if oldValue == nil { update() } }
    }
    @ObservationIgnored private let store: UserDefaults
    @ObservationIgnored private let now: () -> Date

    init(store: UserDefaults = .standard, now: @escaping () -> Date = Date.init) {
        self.store = store
        self.now = now
        mode = store.string(forKey: Self.key).flatMap(Mode.init) ?? .automatic
        look = store.string(forKey: Self.lookKey).flatMap(MapLook.init) ?? .signature
        detail = store.string(forKey: Self.detailKey).flatMap(MapDetail.init) ?? .normal
        update()
    }

    func update() {
        var wanted = look.theme(isDay: isDay)
        #if DEBUG
        if let forced = MapTheme.forced { wanted = forced }
        #endif
        // On ne prévient les écrans que d'un vrai changement.
        if wanted.name != theme.name { theme = wanted }
    }

    var isDay: Bool {
        switch mode {
        case .light: true
        case .dark: false
        case .automatic: SunClock.isDay(at: now(), place ?? SunClock.guess(at: now()))
        }
    }
}
