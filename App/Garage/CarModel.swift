import Foundation

/// Une voiture du catalogue. Les fichiers viennent de `Tools/make_cars.py`.
struct CarModel: Identifiable, Hashable {
    enum Category: String, CaseIterable {
        case daily = "Quotidien", leisure = "Plaisir", circuit = "Circuit"
    }

    let id: String
    let name: String
    let category: Category
    /// Longueur en mètres.
    let length: Double
    /// Rayon des roues en mètres, pour qu'elles tournent à la bonne cadence.
    let wheelRadius: Double

    /// Les voitures de circuit attendent le mode Course : on ne les conduit pas sur route ouverte.
    var isDrivable: Bool { category != .circuit }
    var url: URL? { Bundle.main.url(forResource: id, withExtension: "glb") }

    static let all: [CarModel] = [
        .init(id: "berline", name: "Berline", category: .daily, length: 4.16, wheelRadius: 0.284),
        .init(id: "grande-berline", name: "Grande berline", category: .daily, length: 4.71, wheelRadius: 0.284),
        .init(id: "break", name: "Break", category: .daily, length: 4.34, wheelRadius: 0.284),
        .init(id: "familiale", name: "Familiale", category: .daily, length: 4.77, wheelRadius: 0.340),
        .init(id: "suv", name: "SUV", category: .daily, length: 4.77, wheelRadius: 0.395),
        .init(id: "citadine", name: "Citadine", category: .daily, length: 3.65, wheelRadius: 0.340),
        .init(id: "pick-up", name: "Pick-up", category: .daily, length: 5.11, wheelRadius: 0.422),
        .init(id: "muscle", name: "Muscle", category: .leisure, length: 4.17, wheelRadius: 0.285),
        .init(id: "classique", name: "Classique", category: .leisure, length: 4.75, wheelRadius: 0.370),
        .init(id: "coupe-sport", name: "Coupé sport", category: .leisure, length: 4.59, wheelRadius: 0.313),
        .init(id: "supercar", name: "Supercar", category: .leisure, length: 4.31, wheelRadius: 0.317),
        .init(id: "hypercar", name: "Hypercar", category: .leisure, length: 4.76, wheelRadius: 0.317),
        .init(id: "legende", name: "Légende", category: .leisure, length: 4.28, wheelRadius: 0.313),
        .init(id: "gt-circuit", name: "GT", category: .circuit, length: 4.59, wheelRadius: 0.313),
        .init(id: "supercar-circuit", name: "Supercar GT", category: .circuit, length: 4.33, wheelRadius: 0.317),
        .init(id: "muscle-circuit", name: "Muscle GT", category: .circuit, length: 4.17, wheelRadius: 0.285),
        .init(id: "prototype-circuit", name: "Prototype", category: .circuit, length: 4.77, wheelRadius: 0.313)
    ]

    static func named(_ id: String) -> CarModel { all.first { $0.id == id } ?? all[0] }
}
