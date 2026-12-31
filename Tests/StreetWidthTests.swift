import XCTest
@testable import RoadApp

final class StreetWidthTests: XCTestCase {
    private func walls(_ gap: Double, _ other: Double? = nil, from x0: Double = -10, to x1: Double = 210) -> [(PlanePoint, PlanePoint)] {
        [gap, -(other ?? gap)].map { (PlanePoint(x: x0, y: $0), PlanePoint(x: x1, y: $0)) }
    }

    private func street(_ x0: Double = 0, _ x1: Double = 200, id: Double = 1) -> StreetWidth.Street {
        .init(id: id, points: [.init(x: x0, y: 0), .init(x: x1, y: 0)], widest: 9.6)
    }

    private func surface(_ x0: Double, _ x1: Double, half: Double) -> [PlanePoint] {
        [.init(x: x0, y: -half), .init(x: x1, y: -half), .init(x: x1, y: half), .init(x: x0, y: half)]
    }

    /// Largeur peinte à cet endroit de la rue.
    private func painted(_ bands: [StreetWidth.Band], at x: Double) -> Double {
        let rings = bands.flatMap(\.rings)
        return stride(from: -8, through: 8, by: 0.05).filter { y in rings.contains { Outline.contains(.init(x: x, y: y), $0) } }.count.asDouble * 0.05
    }

    /// Quatorze mètres entre façades, comme souvent à Bruxelles : pas un trottoir de cinq mètres.
    func testAStreetFillsTheSpaceBetweenItsHouses() {
        XCTAssertEqual(StreetWidth.bands([street()], walls: walls(7)).first?.width ?? 0, 9.6, accuracy: 0.01)
        XCTAssertEqual(StreetWidth.bands([street()], walls: walls(7, 6)).first?.width ?? 0, 7.6, accuracy: 0.01, "jamais sur le trottoir d'en face")
    }

    func testAlleysAndCountryRoadsStayAsTheyAre() {
        XCTAssertTrue(StreetWidth.bands([street()], walls: walls(4)).isEmpty)
        XCTAssertTrue(StreetWidth.bands([street()], walls: walls(40)).isEmpty)
    }

    /// Là où la carte connaît le vrai bord de la route, on ne peint rien ; sa largeur standard, elle, est trop fine.
    func testDetailedRoadsAreLeftAlone() {
        let found = StreetWidth.bands([street()], walls: walls(7), surfaces: [surface(80, 120, half: 4)])
        XCTAssertEqual(found.count, 2)
        XCTAssertEqual(painted(found, at: 100), 0)
        XCTAssertTrue(StreetWidth.bands([street()], walls: walls(7), surfaces: [surface(-5, 205, half: 4)]).isEmpty)
        XCTAssertEqual(StreetWidth.bands([street()], walls: walls(7), surfaces: [surface(-5, 205, half: 2)]).first?.width, 9.6)
        XCTAssertEqual(painted(StreetWidth.bands([street()], walls: walls(7), raised: [surface(80, 120, half: 3)]), at: 100), 0, "jamais sur un pont")
    }

    /// Un petit trou dans la carte détaillée ne fait pas apparaître un morceau de rue isolé.
    func testSmallHolesInTheDetailedMapAreIgnored() {
        XCTAssertTrue(StreetWidth.bands([street()], walls: walls(7), surfaces: [surface(-5, 90, half: 4), surface(105, 205, half: 4)]).isEmpty)
    }

    /// Avenue à deux sens séparés par un tram : élargir chaque sens recouvrirait l'autre et les rails.
    func testADualCarriagewayIsLeftToTheMap() {
        func lane(_ y: Double, id: Double) -> StreetWidth.Street { .init(id: id, points: [.init(x: 0, y: y), .init(x: 200, y: y)], widest: 11) }
        for ids in [(1.0, 2.0), (1, 1)] {
            XCTAssertTrue(StreetWidth.bands([lane(5, id: ids.0), lane(-5, id: ids.1)], walls: walls(11)).isEmpty)
        }
    }

    /// Les copies sans identifiant ne forment pas une seule rue, et s'effacent devant la vraie.
    func testNamelessCopiesAreJudgedOneByOne() {
        func lane(_ y: Double, id: Double, from: Double = 0) -> StreetWidth.Street { .init(id: id, points: [.init(x: from, y: y), .init(x: from + 200, y: y)], widest: 11) }
        let far = (0..<6).map { lane(300 + 60 * Double($0), id: 0) }
        let avenue = [lane(5, id: 0), lane(-5, id: 0)]
        XCTAssertTrue(StreetWidth.bands(avenue + far, walls: walls(11)).isEmpty)
        XCTAssertEqual(StreetWidth.bands([street(), lane(1, id: 0)], walls: walls(7)).count, StreetWidth.bands([street()], walls: walls(7)).count)
    }

    /// Rue partagée avec un tram : élargie, mais sous les rails. Un tram qui la croise n'y change rien.
    func testRailsAreNeverCovered() {
        let along: [PlanePoint] = [.init(x: -50, y: 1.5), .init(x: 250, y: 1.5)], across: [PlanePoint] = [.init(x: 100, y: -50), .init(x: 100, y: 50)]
        let shared = StreetWidth.bands([street()], walls: walls(7), rails: [along])
        XCTAssertTrue(shared.flatMap(\.rings).isEmpty)
        XCTAssertFalse(shared.flatMap(\.under).isEmpty)
        let crossed = StreetWidth.bands([street()], walls: walls(7), rails: [across]), rail = PlanePoint(x: 100, y: 0)
        XCTAssertFalse(crossed.flatMap(\.rings).contains { Outline.contains(rail, $0) })
        XCTAssertTrue(crossed.flatMap(\.under).contains { Outline.contains(rail, $0) })
        XCTAssertTrue(crossed.flatMap(\.rings).contains { Outline.contains(.init(x: 50, y: 0), $0) })
    }

    /// Ni marche ni bout arrondi : la largeur rejoint celle de la carte, ou celle de la rue suivante.
    func testTheWidthChangesSmoothly() {
        let joined = StreetWidth.bands([street()], walls: walls(7), surfaces: [surface(101, 205, half: 3.2)])
        XCTAssertEqual(painted(joined, at: 101), 6.4, accuracy: 0.7)
        let two = StreetWidth.bands([street(0, 100), street(100, 200, id: 2)], walls: walls(7, to: 99) + walls(5.4, from: 101))
        XCTAssertEqual(two.count, 2)
        for bands in [joined, two] {
            let widths = stride(from: 20.0, to: 100, by: 2).map { painted(bands, at: $0) }
            XCTAssertTrue(zip(widths, widths.dropFirst()).allSatisfy { abs($0 - $1) < 0.9 }, "\(widths)")
        }
        XCTAssertEqual(painted(two, at: 98), painted(two, at: 102), accuracy: 0.5)
    }

    /// La carte coupe une rue au bord de ses carrés : les deux morceaux gardent la même largeur.
    func testAStreetCutByTheMapKeepsOneWidth() {
        let bands = StreetWidth.bands([street(0, 110), street(90, 200)], walls: walls(7, to: 120) + walls(5.5, from: 120))
        XCTAssertEqual(Set(bands.map(\.width)).count, 1)
    }
}

private extension Int { var asDouble: Double { Double(self) } }
