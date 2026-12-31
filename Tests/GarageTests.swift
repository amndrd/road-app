import SceneKit
import XCTest
@testable import RoadApp

@MainActor
final class GarageTests: XCTestCase {
    func testEveryCarHasFourWheelsAndPaint() throws {
        for model in CarModel.all {
            let url = try XCTUnwrap(model.url, model.id)
            let car = try XCTUnwrap(CarNode.load(url), model.id)
            let (low, high) = car.boundingBox
            XCTAssertEqual(Double(high.z - low.z), model.length, accuracy: 0.03, model.id)
            for name in ["wheel_fl", "wheel_fr", "wheel_rl", "wheel_rr"] {
                let wheel = try XCTUnwrap(car.childNode(withName: name, recursively: false), "\(model.id) \(name)")
                // Le moyeu est à hauteur de rayon : la roue touche le sol et tourne au bon rythme.
                XCTAssertEqual(Double(wheel.position.y), model.wheelRadius, accuracy: 0.02, "\(model.id) \(name)")
                XCTAssertEqual(name.hasSuffix("fl") || name.hasSuffix("fr"), wheel.position.z > 0, "\(model.id) \(name)")
            }
            var materials: Set<String> = []
            car.enumerateHierarchy { node, _ in materials.formUnion(node.geometry?.materials.compactMap(\.name) ?? []) }
            XCTAssertTrue(materials.isSuperset(of: ["Paint", "Glass", "Rim", "Tire", "TailLight"]), "\(model.id) \(materials)")
        }
    }

    func testChosenCarIsRemembered() throws {
        let store = try XCTUnwrap(UserDefaults(suiteName: "garage-tests"))
        store.removePersistentDomain(forName: "garage-tests")
        XCTAssertEqual(Garage(store: store).style, CarStyle())
        let style = CarStyle(modelID: "suv", paint: 0xC62828, accent: 0x14171D, rims: 0x20242B)
        Garage(store: store).style = style
        XCTAssertEqual(Garage(store: store).style, style)
    }

    /// Le choix est purement visuel : toutes les voitures se gardent, celles de circuit aussi.
    func testEveryCarCanBeChosen() throws {
        let store = try XCTUnwrap(UserDefaults(suiteName: "garage-tests-circuit"))
        store.removePersistentDomain(forName: "garage-tests-circuit")
        for model in CarModel.all {
            Garage(store: store).style = CarStyle(modelID: model.id)
            XCTAssertEqual(Garage(store: store).style.model, model)
        }
    }

    func testWheelsRollWithTheRoadAndNeverSeemToTurnBackwards() {
        var wheels = WheelSpin()
        wheels.roll(to: 100, radius: 1)
        XCTAssertEqual(wheels.angle, 0)
        wheels.roll(to: 100.1, radius: 1)
        XCTAssertEqual(wheels.angle, 0.1 * 180 / .pi, accuracy: 1e-6)
        let before = wheels.angle
        wheels.roll(to: 105, radius: 1)
        XCTAssertEqual(wheels.angle - before, WheelSpin.maximumStep, accuracy: 1e-9)
        wheels.roll(to: 105, radius: 1)
        XCTAssertEqual(wheels.angle - before, WheelSpin.maximumStep, accuracy: 1e-9)
    }

    func testColorsSurviveARoundTrip() {
        for hex in CarStyle.paints + CarStyle.accents + CarStyle.rimColors { XCTAssertEqual(UIColor(hex: hex).hex, hex) }
    }
}
