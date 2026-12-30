import XCTest
@testable import RoadApp

final class StreetWidthTests: XCTestCase {
    /// Rue d'ouest en est, avec une façade à `gap` mètres de l'axe de chaque côté.
    private func bands(gap: Double, otherSide: Double? = nil, oneWay: Bool = true, widest: Double = 9.6, surfaces: [[PlanePoint]] = []) -> [StreetWidth.Band] {
        let walls = [gap, -(otherSide ?? gap)].map { (PlanePoint(x: -10, y: $0), PlanePoint(x: 210, y: $0)) }
        let street = StreetWidth.Street(points: [.init(x: 0, y: 0), .init(x: 200, y: 0)], widest: widest, isOneWay: oneWay)
        return StreetWidth.bands([street], walls: walls, surfaces: surfaces)
    }

    /// Quatorze mètres entre façades, comme souvent à Bruxelles : une voie et deux files garées, pas un trottoir de 5 m.
    func testAStreetFillsTheSpaceBetweenItsHouses() throws {
        let band = try XCTUnwrap(bands(gap: 7).first)
        XCTAssertEqual(band.width, 9.6, accuracy: 0.01)
        XCTAssertEqual(band.driven, 5.6, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(bands(gap: 5.5).first).driven, 6.6, accuracy: 0.01, "trop étroite pour s'y garer des deux côtés")
        XCTAssertEqual(try XCTUnwrap(bands(gap: 7, otherSide: 6).first).width, 7.6, accuracy: 0.01, "jamais sur le trottoir d'en face")
    }

    func testAlleysAndCountryRoadsStayAsTheyAre() {
        XCTAssertTrue(bands(gap: 4).isEmpty)
        XCTAssertTrue(bands(gap: 40).isEmpty)
    }

    /// Là où la carte connaît le vrai bord de la route, on ne dessine rien ; sa largeur standard, elle, est trop fine.
    func testDetailedRoadsAreLeftAlone() {
        func surface(_ x0: Double, _ x1: Double, half: Double) -> [PlanePoint] {
            [.init(x: x0, y: -half), .init(x: x1, y: -half), .init(x: x1, y: half), .init(x: x0, y: half)]
        }
        let found = bands(gap: 7, surfaces: [surface(80, 120, half: 4)])
        XCTAssertEqual(found.count, 2)
        XCTAssertTrue(found.allSatisfy { $0.points.allSatisfy { !($0.x > 80 && $0.x < 120) } })
        XCTAssertTrue(bands(gap: 7, surfaces: [surface(-5, 205, half: 4)]).isEmpty)
        XCTAssertEqual(bands(gap: 7, surfaces: [surface(-5, 205, half: 2)]).first?.width, 9.6)
    }
}
