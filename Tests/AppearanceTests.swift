import CoreLocation
import XCTest
@testable import RoadApp

@MainActor
final class AppearanceTests: XCTestCase {
    private func date(_ text: String) throws -> Date { try XCTUnwrap(ISO8601DateFormatter().date(from: text)) }

    /// Comparé à des lieux et des dates dont on connaît la réponse.
    func testDayAndNightFollowTheSun() throws {
        let paris = CLLocationCoordinate2D(latitude: 48.857, longitude: 2.352)
        let sydney = CLLocationCoordinate2D(latitude: -33.87, longitude: 151.21)
        let tromso = CLLocationCoordinate2D(latitude: 69.65, longitude: 18.96)
        // Solstice d'été à Paris : lever vers 3 h 47, coucher vers 19 h 58 (heure universelle).
        XCTAssertFalse(SunClock.isDay(at: try date("2026-06-21T03:37:00Z"), paris))
        XCTAssertTrue(SunClock.isDay(at: try date("2026-06-21T03:57:00Z"), paris))
        XCTAssertTrue(SunClock.isDay(at: try date("2026-06-21T19:48:00Z"), paris))
        XCTAssertFalse(SunClock.isDay(at: try date("2026-06-21T20:08:00Z"), paris))
        // Solstice d'hiver : lever vers 7 h 41, coucher vers 15 h 56.
        XCTAssertFalse(SunClock.isDay(at: try date("2026-12-21T07:31:00Z"), paris))
        XCTAssertTrue(SunClock.isDay(at: try date("2026-12-21T07:51:00Z"), paris))
        XCTAssertFalse(SunClock.isDay(at: try date("2026-12-21T16:06:00Z"), paris))
        // À l'autre bout du monde, et au-delà du cercle polaire.
        XCTAssertTrue(SunClock.isDay(at: try date("2026-12-21T02:00:00Z"), sydney))
        XCTAssertFalse(SunClock.isDay(at: try date("2026-12-21T14:00:00Z"), sydney))
        XCTAssertTrue(SunClock.isDay(at: try date("2026-06-21T23:00:00Z"), tromso))
        XCTAssertFalse(SunClock.isDay(at: try date("2026-12-21T11:00:00Z"), tromso))
    }

    /// Chaque niveau en montre au moins autant que le précédent, et aucun ne cache ce qui sert à conduire.
    func testDetailOnlyGrows() {
        let levels = MapDetail.allCases.map { Set($0.layers.filter(\.isVisible).map(\.id)) }
        XCTAssertTrue(levels[0].isStrictSubset(of: levels[1]))
        XCTAssertTrue(levels[1].isStrictSubset(of: levels[2]))
        XCTAssertFalse(MapDetail.light.hasFacades)
        XCTAssertTrue(MapDetail.normal.hasFacades)
        let needed: Set = ["route-line", "signals-icons", "cameras-icons", "turn-bubbles", "side-streets", "current-street", "buildings"]
        XCTAssertTrue(needed.isDisjoint(with: MapDetail.light.layers.map(\.id)))
    }

    func testTheZoneGivesARoughPlace() throws {
        let brussels = try XCTUnwrap(TimeZone(identifier: "Europe/Brussels"))
        XCTAssertEqual(SunClock.guess(from: brussels, at: try date("2026-07-01T12:00:00Z")).longitude, 15, accuracy: 0.1)
        XCTAssertEqual(SunClock.guess(from: brussels, at: try date("2026-01-01T12:00:00Z")).longitude, 15, accuracy: 0.1)
    }

    func testTheChoiceIsRememberedAndWinsOverTheSun() throws {
        let store = try XCTUnwrap(UserDefaults(suiteName: "appearance-tests"))
        store.removePersistentDomain(forName: "appearance-tests")
        var now = try date("2026-06-21T12:00:00Z")
        let appearance = Appearance(store: store) { now }
        appearance.place = CLLocationCoordinate2D(latitude: 48.857, longitude: 2.352)
        XCTAssertEqual(appearance.mode, .automatic)
        XCTAssertFalse(appearance.theme.isDark)
        now = try date("2026-06-21T23:00:00Z")
        appearance.update()
        XCTAssertTrue(appearance.theme.isDark)
        appearance.mode = .light
        XCTAssertFalse(appearance.theme.isDark)
        XCTAssertEqual(Appearance(store: store) { now }.mode, .light)
        appearance.mode = .dark
        XCTAssertTrue(appearance.theme.isDark)
        appearance.look = .classic
        XCTAssertEqual(appearance.theme.name, MapTheme.classicNight.name)
        XCTAssertEqual(Appearance(store: store) { now }.look, .classic)
        // Un style retiré de l'app : on revient à Signature.
        store.set("paper", forKey: "map-look")
        XCTAssertEqual(Appearance(store: store) { now }.look, .signature)
        XCTAssertEqual(appearance.detail, .normal)
        appearance.detail = .light
        XCTAssertEqual(Appearance(store: store) { now }.detail, .light)
    }
}
