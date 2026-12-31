import CoreLocation
import XCTest
@testable import RoadApp

/// Hauteurs relevées par la Région de Bruxelles-Capitale.
final class MeasuredLevelsTests: XCTestCase {
    private func box(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double) -> [PlanePoint] {
        [(x0, y0), (x1, y0), (x1, y1), (x0, y1)].map { PlanePoint(x: $0.0, y: $0.1) }
    }

    private func building(_ ring: [PlanePoint], id: Double = 7, height: Double = 4, type: String = "building") -> CityBuilding {
        CityBuilding(id: id, height: height, base: 0, type: type, polygons: [[ring]])!
    }

    private func level(_ height: Double, _ ring: [PlanePoint]) -> MeasuredLevels.Placed {
        .init(height: height, rings: [ring], box: .init(around: ring))
    }

    private func measured(_ one: CityBuilding, _ levels: [MeasuredLevels.Placed]) -> CityBuilding {
        one.measured(with: levels, box: .init(around: one.pieces.flatMap(\.outline)))
    }

    private func area(_ all: some Collection<CityBuilding>) -> Double { all.reduce(0) { $0 + $1.area } }

    /// Une avancée basse sur la rue, un corps plus haut derrière.
    func testALowFrontKeepsItsOwnHeight() {
        let school = measured(building(box(0, 0, 40, 30)), [level(5.5, box(0, 0, 40, 10)), level(19, box(0, 10, 40, 30))])
        let volumes = school.volumes
        XCTAssertEqual(volumes.map(\.height), [19, 5.5])
        XCTAssertEqual(area(volumes), 1200, accuracy: 5, "les niveaux se partagent le terrain, sans trou ni doublon")
        XCTAssertEqual(volumes.map { CityBuilding.owner($0.id) }, [7, 7])
        XCTAssertEqual(volumes[0].id, 7, "le corps principal garde son numéro")
        XCTAssertEqual(CityBuilding.simpleHeights([7: school], drawn: CityBuilding.drawn([7: school], fresh: [7], after: [:])),
                       [7: .init(main: 19, low: 5.5)], "le volume simple reste sous l'avancée")
    }

    func testASingleLevelOnlyChangesTheHeight() {
        let house = measured(building(box(0, 0, 8, 10)), [level(9, box(0.3, 0, 8.2, 10)), level(9.8, box(2, 2, 4, 4))])
        XCTAssertEqual(house.volumes.count, 1)
        XCTAssertEqual(house.height, 9, accuracy: 0.3)
        XCTAssertEqual(house.shape, building(box(0, 0, 8, 10)).shape)
    }

    func testABuildingMissingFromTheSurveyIsLeftAlone() {
        XCTAssertEqual(measured(building(box(0, 0, 40, 30)), []).height, 4)
        XCTAssertEqual(measured(building(box(0, 0, 40, 30)), [level(19, box(0, 0, 40, 5))]).volumes.map(\.height), [4], "moins de la moitié couverte")
    }

    func testMapPiecesDisappearUnderAMeasuredBuilding() {
        let whole = measured(building(box(0, 0, 40, 30)), [level(5.5, box(0, 0, 40, 10)), level(19, box(0, 10, 40, 30))])
        let piece = building(box(5, 12, 15, 22), id: 8, height: 30, type: "building:part"), other = building(box(60, 0, 70, 10), id: 9, type: "building:part")
        let all = [7: whole, 8: piece, 9: other] as [Double: CityBuilding]
        let drawn = CityBuilding.drawn(all, fresh: [7, 8, 9], after: [:])
        XCTAssertNil(drawn[8])
        XCTAssertNotNil(drawn[9])
        // Au passage suivant, seul un nouveau voisin est calculé : le reste ne change pas.
        let next = CityBuilding.drawn(all.merging([10: building(box(80, 0, 90, 10), id: 10)]) { a, _ in a }, fresh: [10], after: drawn)
        XCTAssertEqual(Set(next.keys), Set(drawn.keys).union([10]))
        XCTAssertEqual(CityBuilding.drawn([9: other], fresh: [9], after: drawn).count, 1, "les quartiers oubliés libèrent leur place")
    }

    /// Redécoupé, un bâtiment peut quitter un carré : son ancien niveau ne doit pas y rester.
    func testAnOldLevelLeavesItsTile() throws {
        let origin = CLLocationCoordinate2D(latitude: 50.8379, longitude: 4.3371), plane = LocalPlane(origin: origin)
        let tile = CityTile(z: 15, containing: origin), next = CityTile(z: 15, x: tile.x + 1, y: tile.y), edge = tile.box(in: plane).high.x
        func cut(_ middle: Double) -> [Double: CityBuilding] {
            let one = measured(building(box(edge - 40, 0, edge + 20, 30)), [level(19, box(edge - 40, 0, middle, 30)), level(5.5, box(middle, 0, edge + 20, 30))])
            return CityBuilding.drawn([7: one], fresh: [7], after: [:])
        }
        let empty = [tile: [:], next: [:]] as [CityTile: [Double: CityBuilding]]
        let before = empty.merging(CityTile.fill(empty, with: cut(edge + 10), plane: plane)) { $1 }
        XCTAssertEqual(before[next]?.count, 2)
        let after = before.merging(CityTile.fill(before, with: cut(edge - 10), plane: plane)) { $1 }
        XCTAssertEqual(after[next]?.values.map(\.height), [5.5])
        XCTAssertEqual(after[tile]?.count, 2)
    }

    /// Le fichier livré avec l'app : une tour connue, et une ville qu'il ne couvre pas.
    func testTheSurveyKnowsBrusselsOnly() throws {
        for (place, expected) in [((50.8379, 4.3371), 140.0...155), ((48.8738, 2.295), 4.0...4)] {
            let plane = LocalPlane(origin: .init(latitude: place.0, longitude: place.1))
            let tower = MeasuredLevels.shared.measured([7: building(box(-8, -8, 8, 8))], plane: plane)[7]!
            XCTAssertTrue(tower.isMeasured)
            XCTAssertTrue(expected ~= tower.height, "\(tower.height) m")
        }
    }
}
