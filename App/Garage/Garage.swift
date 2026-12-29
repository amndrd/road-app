import Foundation
import Observation

/// Garde en mémoire la voiture de l'utilisateur, sur le téléphone seulement.
@MainActor
@Observable
final class Garage {
    private static let key = "car-style"
    @ObservationIgnored private let store: UserDefaults

    var style: CarStyle {
        didSet { store.set(try? JSONEncoder().encode(style), forKey: Self.key) }
    }

    init(store: UserDefaults = .standard) {
        self.store = store
        var saved = store.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(CarStyle.self, from: $0) } ?? CarStyle()
        #if DEBUG
        // Pour les captures : « -car suv -paint C62828 ».
        if let car = store.string(forKey: "car") { saved = CarStyle(modelID: car) }
        if let paint = store.string(forKey: "paint").flatMap({ Int($0, radix: 16) }) { saved.paint = paint }
        #endif
        style = saved.model.isDrivable ? saved : CarStyle()
    }
}
