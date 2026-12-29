import SwiftUI
import UIKit

/// Reçoit tous les doigts posés sur la carte. Le contrôleur les lit une fois par image.
struct MapTouches: UIViewRepresentable {
    let controller: DriveController

    func makeUIView(context: Context) -> TouchView {
        let view = TouchView()
        view.controller = controller
        view.isMultipleTouchEnabled = true
        controller.touches = view
        return view
    }

    func updateUIView(_ view: TouchView, context: Context) {}

    final class TouchView: UIView {
        weak var controller: DriveController?
        private var active: [UITouch] = []

        /// Deux doigts au plus ; les suivants sont ignorés.
        var fingers: [MapGesture.Finger] {
            active.prefix(2).map { .init(id: ObjectIdentifier($0).hashValue, position: $0.location(in: self)) }
        }

        /// Le bouton d'information de Mapbox, en bas à droite, doit rester accessible.
        override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
            let corner = CGRect(x: bounds.maxX - 56, y: bounds.maxY - safeAreaInsets.bottom - 34, width: 56, height: 200)
            return bounds.contains(point) && !corner.contains(point)
        }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            active += touches
            controller?.fingersDown(fingers, tapCount: touches.map(\.tapCount).max() ?? 1)
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { lift(touches, cancelled: false) }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { lift(touches, cancelled: true) }

        private func lift(_ touches: Set<UITouch>, cancelled: Bool) {
            active.removeAll { touches.contains($0) }
            controller?.fingersUp(fingers, cancelled: cancelled)
        }
    }
}
