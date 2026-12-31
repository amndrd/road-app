import UIKit

/// Table qui remplace les couleurs que Mapbox ne laisse pas régler : marquages, bords de ponts, arbres.
/// Elle ne touche pas à nos propres éléments (itinéraire, immeubles, étiquettes).
enum MapPalette {
    /// Bande de 32 carrés : rouge en largeur, vert en hauteur, bleu d'un carré à l'autre.
    static let table: UIImage = {
        let n = 32
        var pixels = [UInt8](repeating: 255, count: n * n * n * 4)
        for b in 0..<n {
            for g in 0..<n {
                for r in 0..<n {
                    let scale = 1 / Double(n - 1)
                    let c = replace(red: Double(r) * scale, green: Double(g) * scale, blue: Double(b) * scale)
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
    }()

    private static func replace(red r: Double, green g: Double, blue b: Double) -> (Double, Double, Double) {
        let high = max(r, g, b), low = min(r, g, b)
        let saturation = high > 0 ? (high - low) / high : 0
        if saturation < 0.12 {
            // Lignes blanches : discrètes. Bords de ponts gris : bleu nuit.
            return high > 0.98 ? (0.68, 0.74, 0.92) : (0.14 * high, 0.19 * high, 0.40 * high)
        }
        // Aéroports : Mapbox impose un bleu vif, qu'on prendrait pour de l'eau.
        if b == high, b > 0.3, g < 0.5 * b, r < 0.35 * b { return (0.224, 0.275, 0.447) }
        // Haies au sol : Mapbox assombrit la couleur des parcs jusqu'au noir.
        if b == high, high < 0.3, g > 2 * r { return (0.08, 0.43, 0.44) }
        guard b < high else { return (r, g, b) }
        if g >= r { return (0.10 * high, 0.62 * high, 0.60 * high) } // feuillage : vert canard
        if g > 0.7 * r && r > 0.6 { return (0.55, 0.62, 0.84) } // lignes jaunes : presque fondues dans la route
        return (r, g, b)
    }
}
