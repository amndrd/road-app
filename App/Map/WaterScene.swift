import MapboxMaps
import UIKit

/// Habille l'eau : rives adoucies et petits reflets qui apparaissent et s'effacent lentement.
@MainActor
final class WaterScene {
    private static let glints = ["water-glints-a", "water-glints-b"]
    private static let period: TimeInterval = 2.6

    private let map: MapboxMap
    private var turn = 0
    private var lastTurn = Date.distantPast

    init(map: MapboxMap) throws {
        self.map = map
        for layer in Self.shores { try map.addLayer(with: layer, layerPosition: .below("ground-bridge")) }
        for (index, id) in Self.glints.enumerated() {
            try map.addImage(Self.pattern(seed: UInt64(index + 1)), id: id)
            try map.addLayer(with: [
                "id": id, "type": "fill", "source": "streets", "source-layer": "water", "minzoom": 13, "slot": "bottom",
                "paint": ["fill-pattern": id, "fill-emissive-strength": 0.8, "fill-opacity": index == 0 ? 0.85 : 0.25,
                          "fill-opacity-transition": ["duration": Self.period * 1000, "delay": 0]] as [String: Any]
            ], layerPosition: .below("ground-bridge"))
        }
    }

    /// Appelée pendant la conduite seulement : à l'arrêt, l'eau se fige et la carte ne travaille pas pour rien.
    func update() {
        guard Date().timeIntervalSince(lastTurn) > Self.period else { return }
        lastTurn = Date()
        turn += 1
        for (index, id) in Self.glints.enumerated() {
            try? map.setLayerProperty(for: id, property: "fill-opacity", value: (turn + index) % 2 == 0 ? 0.85 : 0.25)
        }
    }

    private static var shores: [[String: Any]] { [("water-shallow", 34.0, 26.0, MapTheme.current.shallow, 0.75), ("water-shore", 7.0, 5.0, MapTheme.current.shore, 0.55)].map { id, width, blur, color, opacity in
        ["id": id, "type": "line", "source": "streets", "source-layer": "water", "minzoom": 13, "slot": "bottom",
         "layout": ["line-join": "round"],
         "paint": ["line-color": StyleColor(color).rawValue, "line-emissive-strength": 0.6, "line-opacity": opacity,
                   "line-width": meters(width), "line-blur": meters(blur)] as [String: Any]]
    } }

    private static func meters(_ width: Double) -> [Any] {
        ["interpolate", ["exponential", 2], ["zoom"], 14, width * 0.16, 20, width * 10.3]
    }

    /// Petits traits doux, qui se raccordent d'un bord à l'autre de l'image.
    private static func pattern(seed: UInt64) -> UIImage {
        let side = 256.0, format = UIGraphicsImageRendererFormat()
        format.scale = 2
        format.opaque = false
        var state = seed &* 0x9E37_79B9_7F4A_7C15
        func random(_ range: ClosedRange<Double>) -> Double {
            state ^= state << 13; state ^= state >> 7; state ^= state << 17
            return range.lowerBound + Double(state % 10_000) / 10_000 * (range.upperBound - range.lowerBound)
        }
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { context in
            for _ in 0..<26 {
                let x = random(0...side), y = random(0...side), length = random(8...24), alpha = random(0.18...0.5)
                context.cgContext.setLineCap(.round)
                context.cgContext.setLineWidth(random(0.9...1.6))
                context.cgContext.setStrokeColor(MapTheme.current.glint.withAlphaComponent(alpha).cgColor)
                for dx in [-side, 0, side] { for dy in [-side, 0, side] {
                    context.cgContext.move(to: CGPoint(x: x + dx, y: y + dy))
                    context.cgContext.addQuadCurve(to: CGPoint(x: x + dx + length, y: y + dy), control: CGPoint(x: x + dx + length / 2, y: y + dy - 4))
                    context.cgContext.strokePath()
                } }
            }
        }
    }
}
