import Foundation

/// Chemins et haies qui ne mènent à rien : ni rue, ni parc, ni assez longs pour se suffire.
struct LonePaths: Equatable {
    var paths: Set<Double> = []
    var hedges: Set<Double> = []

    static func find(paths: [(id: Double, points: [PlanePoint])], hedges: [(id: Double, points: [PlanePoint])],
                     roads: [[PlanePoint]], parks: [[[PlanePoint]]]) -> LonePaths {
        func cell(_ p: PlanePoint, _ size: Double) -> SIMD2<Int32> { .init(Int32((p.x / size).rounded()), Int32((p.y / size).rounded())) }
        var nearRoad = Set<SIMD2<Int32>>()
        for road in roads {
            for (a, b) in zip(road, road.dropFirst()) {
                let steps = max(Int((b - a).length / 4), 1)
                for i in 0...steps {
                    let c = cell(a + (b - a) * (Double(i) / Double(steps)), 8)
                    for x in -1...1 { for y in -1...1 { nearRoad.insert(c &+ .init(Int32(x), Int32(y))) } }
                }
            }
        }
        let greens = parks.compactMap(\.first).map { (Outline.Box(around: $0), $0) }
        func inPark(_ p: PlanePoint) -> Bool { greens.contains { $0.contains(p) && Outline.contains(p, $1) } }

        // Chemins réunis par leurs bouts communs.
        var group = Array(paths.indices), owner: [SIMD2<Int32>: Int] = [:]
        func root(_ i: Int) -> Int { var i = i; while group[i] != i { i = group[i] }; return i }
        for (i, path) in paths.enumerated() {
            for p in path.points {
                let c = cell(p, 2)
                if let other = owner[c] { group[root(i)] = root(other) } else { owner[c] = i }
            }
        }
        var length: [Int: Double] = [:], isUseful: Set<Int> = []
        for (i, path) in paths.enumerated() {
            let r = root(i)
            length[r, default: 0] += zip(path.points, path.points.dropFirst()).reduce(0) { $0 + ($1.1 - $1.0).length }
            if !isUseful.contains(r), path.points.contains(where: { nearRoad.contains(cell($0, 8)) || inPark($0) }) { isUseful.insert(r) }
        }
        let kept = Set(paths.indices.filter { isUseful.contains(root($0)) || length[root($0)] ?? 0 > 80 }.map { paths[$0].id })
        let green = Set(hedges.filter { $0.points.contains(where: inPark) }.map(\.id))
        return .init(paths: Set(paths.map(\.id)).subtracting(kept), hedges: Set(hedges.map(\.id)).subtracting(green))
    }
}
