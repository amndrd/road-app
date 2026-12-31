import XCTest
@testable import RoadApp

final class LonePathsTests: XCTestCase {
    func testOnlyPathsLeadingNowhereAreHidden() {
        func line(_ p: (Double, Double)...) -> [PlanePoint] { p.map { .init(x: $0.0, y: $0.1) } }
        let park = line((500, 0), (600, 0), (600, 100), (500, 100))
        let lone = LonePaths.find(
            paths: [(1, line((100, 100), (110, 110))), (2, line((110, 110), (118, 110))), // au fond d'une cour
                    (3, line((0, 5), (0, 30))), (4, line((0, 30), (20, 45))), // relié à la rue
                    (5, line((520, 50), (540, 50))), (6, line((200, 200), (300, 200)))],
            hedges: [(7, line((100, 90), (120, 90))), (8, line((510, 10), (590, 10)))],
            roads: [line((-900, 0), (400, 0))], parks: [[park]])
        XCTAssertEqual(lone.paths, [1, 2])
        XCTAssertEqual(lone.hedges, [7])
    }
}
