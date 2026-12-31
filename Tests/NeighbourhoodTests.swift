import XCTest
@testable import RoadApp

final class NeighbourhoodTests: XCTestCase {
    /// Rectangle de `width` le long de la rue (x) et `depth` vers le jardin (y).
    private func house(_ id: Double, x: Double, width: Double = 6, depth: Double = 11, y: Double = 0, height: Double = 6, type: String = "building") -> CityBuilding {
        let ring = [(x, y), (x + width, y), (x + width, y + depth), (x, y + depth)].map { PlanePoint(x: $0.0, y: $0.1) }
        return CityBuilding(id: id, height: height, base: 0, type: type, polygons: [[ring]])!
    }

    private func styled(_ all: [CityBuilding], shops: [PlanePoint] = []) -> [Double: CityBuilding] {
        Neighbourhood.styled(Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) }), shops: shops)
    }

    func testEachKindOfHomeIsRecognised() {
        let row = (0..<5).map { house(Double($0 + 1), x: Double($0) * 6) }
        let town = (0..<5).map { house(Double($0 + 11), x: 200 + Double($0) * 6, height: 14) }
        let all = styled(row + town + [house(20, x: 400, width: 12), house(21, x: 500, width: 4, depth: 5, height: 3), house(22, x: 600, width: 25, depth: 20, height: 18)])
        XCTAssertTrue((1...5).allSatisfy { all[Double($0)]?.design == .row })
        XCTAssertTrue((11...15).allSatisfy { all[Double($0)]?.design == .townhouse })
        XCTAssertEqual(all[20]?.design, .house)
        XCTAssertEqual(all[21]?.design, .shed)
        XCTAssertEqual(all[22]?.design, .homes)
    }

    /// Un garage collé à une villa n'en fait pas une maison mitoyenne.
    func testAGarageDoesNotMakeARow() {
        let all = styled([house(1, x: 0, width: 12), house(2, x: 12, width: 4, depth: 6, height: 3)])
        XCTAssertEqual(all[1]?.design, .house)
        XCTAssertEqual(all[2]?.design, .shed)
        XCTAssertEqual(all[2]?.hasWindows, false)
    }

    /// Une rue de maisons n'a aucune vitrine ; un magasin garde la sienne.
    func testOnlyShopsHaveAnOpenGroundFloor() {
        let row = (0..<5).map { house(Double($0 + 1), x: Double($0) * 6, height: 12) }
        XCTAssertTrue(styled(row).values.allSatisfy { !$0.hasShop && $0.facadeBase == CityBuilding.plinth })
        // Le point du commerce est posé sur le trottoir, à 3 m de sa façade.
        let all = styled(row, shops: [PlanePoint(x: 15, y: -3), PlanePoint(x: 15, y: -40)])
        XCTAssertEqual(all.values.filter(\.hasShop).map(\.id), [3])
        XCTAssertEqual(all[3]?.facadeBase, 0)
    }

    /// Le toit suit la rue et change de teinte toutes les deux ou trois maisons. Rien ne traverse la pente.
    func testARowHasVariedRoofsAlongTheStreet() throws {
        for count in 2...12 {
            let all = styled((0..<count).map { house(Double($0 + 1), x: Double($0) * 6) })
            let roofs = SharedRoof.over(all.values).sorted { Outline.Box(around: $0.outline).low.x < Outline.Box(around: $1.outline).low.x }
            XCTAssertEqual(roofs.flatMap(\.members).sorted(), (1...count).map(Double.init), "chaque maison a un toit, un seul")
            for roof in roofs {
                let box = Outline.Box(around: roof.outline)
                XCTAssertGreaterThan(box.high.x - box.low.x, box.high.y - box.low.y, "faîte le long de la rue")
                XCTAssertGreaterThan(roof.eaves, CityBuilding.volumeTop(6), "le volume simple reste sous la pente")
                XCTAssertTrue(roof.chimneys.allSatisfy { $0.allSatisfy(box.widened(by: 0.01).contains) })
            }
            for (a, b) in zip(roofs, roofs.dropFirst()) { XCTAssertNotEqual(a.tint, b.tint) }
        }
    }

    /// Une maison plus profonde ou plus haute garde son propre toit au lieu de se mélanger à celui des voisines.
    func testAHouseThatDiffersKeepsItsOwnRoof() {
        let deep = styled((0..<7).map { house(Double($0 + 1), x: Double($0) * 6, depth: $0 == 3 ? 20 : 11) })
        XCTAssertFalse(SharedRoof.over(deep.values).contains { $0.members.contains(4) })
        XCTAssertEqual(deep[4]?.roof, "parapet")
        let steps = styled((0..<6).map { house(Double($0 + 1), x: Double($0) * 6, height: $0 < 3 ? 6 : 9) })
        XCTAssertTrue(SharedRoof.over(steps.values).allSatisfy { $0.members.isSubset(of: [1, 2, 3]) || $0.members.isSubset(of: [4, 5, 6]) })
        XCTAssertTrue(SharedRoof.over(styled([house(1, x: 0, width: 12)]).values).isEmpty)
    }

    func testABuildingInsideAnotherIsDrawnOnce() {
        let all = [house(1, x: 0, width: 20, depth: 20, height: 12), house(2, x: 5, width: 8, depth: 8, y: 5, height: 11), house(3, x: 20)]
        XCTAssertEqual(CityBuilding.hidden(all), [2])
    }

    /// Les voisins arrivent au fil de la route : ce qui est déjà dessiné ne change plus.
    func testAStyleNeverChangesOnceChosen() {
        let first = styled([house(2, x: 6), house(3, x: 12)])
        let later = Neighbourhood.styled(first.merging([1: house(1, x: 0)]) { old, _ in old }, shops: [PlanePoint(x: 9, y: 0)])
        XCTAssertEqual(later[2]?.style, first[2]?.style)
        XCTAssertEqual(later[1]?.style?.row, first[2]?.style?.row, "la nouvelle maison rejoint la rangée")
        XCTAssertEqual(later[1]?.design, .row)
    }
}
