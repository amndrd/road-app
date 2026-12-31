import XCTest
@testable import RoadApp

final class LayerOrderTests: XCTestCase {
    private let order = LayerOrder(wanted: ["sol", "rues", "immeubles", "itinéraire", "voiture"])

    func testNothingMovesWhenTheOrderIsRight() {
        XCTAssertTrue(order.moves(from: ["sol", "autre", "rues", "immeubles", "itinéraire", "voiture"]).isEmpty)
        XCTAssertTrue(order.moves(from: ["sol", "itinéraire"]).isEmpty)
        XCTAssertTrue(order.moves(from: []).isEmpty)
    }

    func testTheRouteComesBackAboveTheStreets() {
        for start in [["immeubles", "itinéraire", "voiture", "sol", "rues"], ["voiture", "autre", "rues", "sol", "itinéraire"]] {
            var layers = start
            for move in order.moves(from: start) {
                layers.removeAll { $0 == move.id }
                layers.insert(move.id, at: layers.firstIndex(of: move.above)! + 1)
            }
            XCTAssertEqual(layers.filter(order.wanted.contains), order.wanted.filter(start.contains))
        }
    }
}
