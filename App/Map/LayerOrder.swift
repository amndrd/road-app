/// Ordre voulu des couches de la carte. SwiftUI remet parfois les siennes tout en bas après coup :
/// les rues recouvriraient alors l'itinéraire et le halo de la voiture.
struct LayerOrder {
    let wanted: [String]

    /// Déplacements à faire, dans l'ordre, pour retrouver l'ordre voulu. Les couches inconnues ne bougent pas.
    func moves(from current: [String]) -> [(id: String, above: String)] {
        let present = Set(current), known = Set(wanted)
        let goal = wanted.filter(present.contains)
        var order = current.filter(known.contains)
        guard order != goal else { return [] }
        var moves: [(id: String, above: String)] = []
        for (below, id) in zip(goal, goal.dropFirst()) {
            guard let place = order.firstIndex(of: below), place + 1 >= order.count || order[place + 1] != id else { continue }
            order.removeAll { $0 == id }
            order.insert(id, at: order.firstIndex(of: below)! + 1)
            moves.append((id, below))
        }
        return moves
    }
}
