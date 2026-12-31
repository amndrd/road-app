import CoreGraphics
import Foundation
// lit n*.txt, réunit les faces d'un même niveau, écrit les contours simplifiés
struct Level { var solid = 0, height = 0.0, rise = 0.0; var faces: [[[CGPoint]]] = [] }
func area(_ r: [CGPoint]) -> Double { var s = 0.0; for i in r.indices { let a = r[i], b = r[(i+1)%r.count]; s += (a.x-r[0].x)*(b.y-r[0].y)-(b.x-r[0].x)*(a.y-r[0].y) }; return abs(s/2) }
func simple(_ ring: [CGPoint]) -> [CGPoint] {
    var p = ring, i = 0, kept = 0
    while p.count > 3, kept < p.count {
        i %= p.count
        let a = p[(i+p.count-1)%p.count], c = p[i], b = p[(i+1)%p.count], x = b.x-a.x, y = b.y-a.y, l = hypot(x, y)
        let d = l < 0.01 ? hypot(c.x-a.x, c.y-a.y) : abs(x*(c.y-a.y)-y*(c.x-a.x))/l
        if d < 0.35 { p.remove(at: i); i = max(i-1, 0); kept = 0 } else { i += 1; kept += 1 }
    }
    return p
}
func path(_ rings: [[CGPoint]]) -> CGPath { let p = CGMutablePath(); for r in rings { p.addLines(between: r); p.closeSubpath() }; return rings.count > 1 ? p.normalized(using: .evenOdd) : p.normalized() }
func finish(_ l: Level) -> String {
    guard let o = l.faces.first?.first?.first else { return "" }
    var all = l.faces.map { path($0.map { $0.map { CGPoint(x: $0.x-o.x, y: $0.y-o.y) } }) }
    while all.count > 1 { all = stride(from: 0, to: all.count, by: 2).map { $0+1 < all.count ? all[$0].union(all[$0+1]) : all[$0] } }
    var rings: [[CGPoint]] = []
    all[0].applyWithBlock { e in switch e.pointee.type { case .moveToPoint: rings.append([e.pointee.points[0]]); case .addLineToPoint: rings[rings.count-1].append(e.pointee.points[0]); default: break } }
    let kept = rings.map(simple).filter { $0.count > 2 && area($0) > 12 || rings.count == 1 && $0.count > 2 }
    guard !kept.isEmpty else { return "" }
    return "L \(l.solid) \(l.height) \(l.rise)\n" + kept.map { "R " + $0.map { String(format: "%.2f %.2f", $0.x+o.x, $0.y+o.y) }.joined(separator: " ") + "\n" }.joined()
}
let input = CommandLine.arguments[1]
var out = "", current = Level()
let text = try! String(contentsOfFile: input, encoding: .utf8)
text.enumerateLines { line, _ in
    let w = line.split(separator: " ")
    if w[0] == "L" { autoreleasepool { out += finish(current) }; current = Level(solid: Int(w[1])!, height: Double(w[2])!, rise: Double(w[3])!); return }
    let v = w.dropFirst().map { Double($0)! }, ring = stride(from: 0, to: v.count-1, by: 2).map { CGPoint(x: v[$0], y: v[$0+1]) }
    if w[0] == "F" { current.faces.append([ring]) } else { current.faces[current.faces.count-1].append(ring) }
}
out += finish(current)
try! out.write(toFile: input.replacingOccurrences(of: ".txt", with: ".out"), atomically: true, encoding: .utf8)
