import UIKit

/// Table qui remplace les couleurs que Mapbox ne laisse pas régler : marquages, bords de ponts, arbres.
/// Elle ne touche pas à nos propres éléments (itinéraire, immeubles, étiquettes).
enum MapPalette {
    /// Bande de 32 carrés : rouge en largeur, vert en hauteur, bleu d'un carré à l'autre.
    static func table(_ rules: Rules) -> UIImage {
        let n = 32
        var pixels = [UInt8](repeating: 255, count: n * n * n * 4)
        for b in 0..<n {
            for g in 0..<n {
                for r in 0..<n {
                    let scale = 1 / Double(n - 1)
                    let c = rules.replace(red: Double(r) * scale, green: Double(g) * scale, blue: Double(b) * scale)
                    let i = (g * n * n + b * n + r) * 4
                    pixels[i] = UInt8(c.0 * 255)
                    pixels[i + 1] = UInt8(c.1 * 255)
                    pixels[i + 2] = UInt8(c.2 * 255)
                }
            }
        }
        let image = CGImage(width: n * n, height: n, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: n * n * 4,
                            space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                            provider: CGDataProvider(data: Data(pixels) as CFData)!,
                            decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
        return UIImage(cgImage: image)
    }

    typealias Tone = (Double, Double, Double)

    /// Remplacements d'un thème.
    struct Rules {
        /// De nuit, tous les gris et les verts de Mapbox sont reteintés. De jour, ils conviennent presque tels quels.
        var isDark = true
        var marking: Tone = (0.68, 0.74, 0.92)
        /// Lignes jaunes : presque fondues dans la route.
        var yellow: Tone = (0.55, 0.62, 0.84)
        /// Aéroports : Mapbox impose un bleu vif, qu'on prendrait pour de l'eau.
        var airport: Tone = (0.224, 0.275, 0.447)
        var hedge: Tone = (0.08, 0.43, 0.44)
        /// Teinte des bords de ponts et des autres gris.
        var grey: Tone = (0.14, 0.19, 0.40)
        /// De jour, bords beiges des autoroutes et des ponts : fondus dans la route, pour ne pas dessiner de bordure.
        var edge: Tone?

        func replace(red r: Double, green g: Double, blue b: Double) -> Tone {
            let high = max(r, g, b), low = min(r, g, b)
            let saturation = high > 0 ? (high - low) / high : 0
            if !isDark {
                // Terrain d'aéroport : un bleu très pâle, qui ferait penser à de l'eau.
                if b == high, high > 0.94, (0.08...0.22).contains(saturation) { return airport }
                if let edge, high < 0.98, high > 0.6, saturation < 0.35, r >= b - 0.01, r >= g - 0.01 { return edge }
            }
            if saturation < 0.12 {
                if high > 0.98 { return marking }
                if isDark { return (grey.0 * high, grey.1 * high, grey.2 * high) }
                // De jour, seuls les gris foncés dérangent : on les éclaircit.
                guard high < 0.7 else { return (r, g, b) }
                if b < high { return hedge } // Haies en relief : le seul gris foncé et chaud de la carte.
                let t = high / 0.7
                return (grey.0 + (0.7 - grey.0) * t, grey.1 + (0.7 - grey.1) * t, grey.2 + (0.7 - grey.2) * t)
            }
            if b == high, b > 0.3, g < 0.5 * b, r < 0.35 * b { return airport }
            // Haies au sol : Mapbox assombrit la couleur des parcs jusqu'au noir.
            if isDark ? b == high && high < 0.3 && g > 2 * r : high < 0.45 && g == high { return hedge }
            guard b < high else { return (r, g, b) }
            if isDark, g >= r { return (0.10 * high, 0.62 * high, 0.60 * high) } // feuillage : vert canard
            if g > 0.7 * r, r > 0.6, isDark || saturation > 0.35 && r >= g { return yellow }
            return (r, g, b)
        }
    }
}
