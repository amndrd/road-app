import SceneKit
import UIKit

/// Lit nos fichiers .glb pour l'aperçu du garage : SceneKit ne connaît pas ce format.
/// Ne gère que ce que `Tools/make_cars.py` écrit.
enum CarNode {
    private struct File: Decodable {
        struct Node: Decodable { let name: String; let mesh: Int?; let translation: [Float]? }
        struct Mesh: Decodable { let primitives: [Primitive] }
        struct Primitive: Decodable { let attributes: [String: Int]; let indices: Int; let material: Int }
        struct Accessor: Decodable { let bufferView: Int; let byteOffset: Int?; let componentType: Int; let count: Int }
        struct View: Decodable { let byteOffset: Int?; let byteLength: Int }
        struct Material: Decodable {
            struct Surface: Decodable { let baseColorFactor: [CGFloat]?; let roughnessFactor: CGFloat? }
            let name: String
            let pbrMetallicRoughness: Surface?
        }
        let nodes: [Node], meshes: [Mesh], accessors: [Accessor], bufferViews: [View], materials: [Material]
    }

    static func load(_ url: URL) -> SCNNode? {
        guard let data = try? Data(contentsOf: url), data.count > 28, data.prefix(4) == Data("glTF".utf8) else { return nil }
        let length = Int(data[12]) | Int(data[13]) << 8 | Int(data[14]) << 16 | Int(data[15]) << 24
        guard 28 + length <= data.count,
              let file = try? JSONDecoder().decode(File.self, from: data.subdata(in: 20..<20 + length)) else { return nil }
        let binary = data.subdata(in: 28 + length..<data.count)
        let materials = file.materials.map(material)

        func bytes(_ index: Int, size: Int) -> (Data, Int)? {
            guard file.accessors.indices.contains(index) else { return nil }
            let accessor = file.accessors[index]
            let start = (file.bufferViews[accessor.bufferView].byteOffset ?? 0) + (accessor.byteOffset ?? 0)
            guard start + accessor.count * size <= binary.count else { return nil }
            return (binary.subdata(in: start..<start + accessor.count * size), accessor.count)
        }
        func vectors(_ index: Int?, _ semantic: SCNGeometrySource.Semantic) -> SCNGeometrySource? {
            guard let index, let (data, count) = bytes(index, size: 12) else { return nil }
            return SCNGeometrySource(data: data, semantic: semantic, vectorCount: count, usesFloatComponents: true,
                                     componentsPerVector: 3, bytesPerComponent: 4, dataOffset: 0, dataStride: 12)
        }

        let root = SCNNode()
        for node in file.nodes {
            guard let mesh = node.mesh else { continue }
            let part = SCNNode()
            part.name = node.name
            if let t = node.translation { part.position = SCNVector3(t[0], t[1], t[2]) }
            for primitive in file.meshes[mesh].primitives {
                let size = file.accessors[primitive.indices].componentType == 5125 ? 4 : 2
                guard let positions = vectors(primitive.attributes["POSITION"], .vertex),
                      let normals = vectors(primitive.attributes["NORMAL"], .normal),
                      let (indices, count) = bytes(primitive.indices, size: size) else { return nil }
                let element = SCNGeometryElement(data: indices, primitiveType: .triangles, primitiveCount: count / 3, bytesPerIndex: size)
                let geometry = SCNGeometry(sources: [positions, normals], elements: [element])
                geometry.materials = [materials[primitive.material]]
                part.addChildNode(SCNNode(geometry: geometry))
            }
            root.addChildNode(part)
        }
        return root
    }

    static func paint(_ car: SCNNode, with style: CarStyle) {
        let colors = style.colors
        car.enumerateHierarchy { node, _ in
            for material in node.geometry?.materials ?? [] {
                if let color = material.name.flatMap({ colors[$0] }) { material.diffuse.contents = UIColor(hex: color) }
            }
        }
    }

    private static func material(_ source: File.Material) -> SCNMaterial {
        let material = SCNMaterial()
        material.name = source.name
        material.lightingModel = .physicallyBased
        material.isDoubleSided = true
        material.roughness.contents = source.pbrMetallicRoughness?.roughnessFactor ?? 0.6
        if let c = source.pbrMetallicRoughness?.baseColorFactor, let space = CGColorSpace(name: CGColorSpace.linearSRGB),
           let color = CGColor(colorSpace: space, components: [c[0], c[1], c[2], 1]) {
            material.diffuse.contents = UIColor(cgColor: color)
        }
        return material
    }
}
