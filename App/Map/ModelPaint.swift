import UIKit

/// Repeint les modèles 3D (arbres, toits, mobilier) aux couleurs du thème, sans multiplier les fichiers.
@MainActor
enum ModelPaint {
    static func url(_ name: String, _ theme: MapTheme) -> URL? {
        guard let original = Bundle.main.url(forResource: name, withExtension: "glb") else { return nil }
        let colors = theme.materials
        guard !colors.isEmpty, let data = try? Data(contentsOf: original), let painted = painted(data, colors) else { return original }
        // Un nom par combinaison de couleurs : la carte garde en mémoire les modèles déjà lus.
        let key = colors.sorted { $0.key < $1.key }.reduce(5381) { ($0 &* 33) ^ $1.value } & 0xFFFFFF
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("\(name)-\(String(key, radix: 16)).glb")
        return (try? painted.write(to: copy, options: .atomic)) == nil ? original : copy
    }

    /// Un fichier .glb : en-tête de 12 octets, description en JSON, puis les formes, qu'on recopie telles quelles.
    nonisolated static func painted(_ data: Data, _ colors: [String: Int]) -> Data? {
        func number(_ at: Int) -> Int { (0..<4).reduce(0) { $0 | Int(data[data.startIndex + at + $1]) << (8 * $1) } }
        guard data.count > 20, number(0) == 0x4654_6C67 else { return nil }
        let length = number(12)
        guard data.count >= 20 + length,
              var description = try? JSONSerialization.jsonObject(with: data.dropFirst(20).prefix(length)) as? [String: Any],
              let materials = description["materials"] as? [[String: Any]] else { return nil }
        description["materials"] = materials.map { material in
            guard let name = material["name"] as? String, let hex = colors[name] else { return material }
            var material = material, surface = material["pbrMetallicRoughness"] as? [String: Any] ?? [:]
            surface["baseColorFactor"] = [linear(hex >> 16), linear(hex >> 8), linear(hex), 1]
            material["pbrMetallicRoughness"] = surface
            return material
        }
        guard var json = try? JSONSerialization.data(withJSONObject: description) else { return nil }
        while json.count % 4 != 0 { json.append(0x20) }
        let rest = data.dropFirst(20 + length)
        func bytes(_ n: Int) -> Data { Data((0..<4).map { UInt8(n >> (8 * $0) & 0xFF) }) }
        return data.prefix(8) + bytes(20 + json.count + rest.count) + bytes(json.count) + data.dropFirst(16).prefix(4) + json + rest
    }

    private nonisolated static func linear(_ byte: Int) -> Double {
        let c = Double(byte & 0xFF) / 255
        return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }
}
