#if DEBUG
import MapboxMaps
import Observation
import UIKit

/// Surveille la ville pendant les tests automatiques (« -controle YES ») : immeubles absents, façades coupées, fluidité.
@MainActor @Observable
final class CityAudit {
    /// Lu par le test : « relevés 12 immeubles 340 … ».
    private(set) var report = ""

    private static let warmUp = 8
    @ObservationIgnored private var checks = 0
    @ObservationIgnored private var mostSeen = 0
    @ObservationIgnored private var mostMissing = 0
    /// Absents du relevé précédent.
    @ObservationIgnored private var lastGone: Set<Double> = []
    @ObservationIgnored private var frames = 0
    @ObservationIgnored private var lateFrames = 0
    @ObservationIgnored private var longestFrame = 0.0
    /// Moment de cette pause, en secondes depuis l'ouverture de la carte.
    @ObservationIgnored private var longestFrameTime = 0.0
    @ObservationIgnored private var start: CFTimeInterval = 0
    /// Interroger toute une ville fige la carte jusqu'à 1,7 s dans le simulateur : ces images-là ne comptent pas.
    @ObservationIgnored private var isAsking = false
    @ObservationIgnored private var wasAsking = false
    @ObservationIgnored private var lastFrame: CFTimeInterval?

    func watch(_ map: MapboxMap, city: CityScene) async {
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.add(to: .main, forMode: .common)
        defer { link.invalidate() }
        while !Task.isCancelled {
            // La carte bouge entre deux questions : on cherche les immeubles du centre sur tout l'écran.
            let screen = UIScreen.main.bounds
            let middle = CGRect(x: screen.width * 0.15, y: screen.height * 0.3, width: screen.width * 0.7, height: screen.height * 0.55)
            wasAsking = true
            isAsking = true
            let start = map.cameraState
            let before = Set(await features(of: MapScene.ID.buildings, in: screen, of: map).compactMap(\.number))
            var seen = await footprints(in: middle, of: map)
            // Avant et après : un immeuble sorti de l'écran entre-temps n'a pas disparu.
            let volumes = before.union(await features(of: MapScene.ID.buildings, in: screen, of: map).compactMap(\.number))
            let facades = Set(await features(of: CityScene.ID.facades, in: screen, of: map).compactMap(\.number))
            var gone: Set<Double> = [], replaced = 0
            for (id, place) in seen where !volumes.contains(id) && !facades.contains(id) {
                // Un morceau remplacé par le relevé de la Région est dessiné avec son bâtiment.
                if city.isReplaced(id) { replaced += 1; seen[id] = nil; continue }
                // Un monument détaillé, comme l'Arc de Triomphe, remplace l'immeuble simple.
                if await features(of: CityScene.ID.landmarks, in: place, of: map).isEmpty { gone.insert(id) } else { seen[id] = nil }
            }
            isAsking = false
            checks += 1
            // Carte immobile, tout absent compte. En mouvement, les questions tombent à des endroits différents, parfois
            // à 300 m l'un de l'autre : un immeuble doit alors manquer deux fois de suite.
            let missing = (Self.isStill(start, map.cameraState) ? gone : gone.intersection(lastGone)).count
            lastGone = gone
            mostSeen = max(mostSeen, seen.count)
            // Le pire moment compte : un immeuble qui clignote n'est absent que d'un relevé.
            // Les premiers relevés tombent pendant l'ouverture de la carte, quand le quartier arrive encore.
            if checks > Self.warmUp { mostMissing = max(mostMissing, missing) }
            report = "relevés \(checks) immeubles \(mostSeen) absents \(mostMissing) "
                + "visibles \(seen.count) façades \(facades.intersection(seen.keys).count) coupés \(city.cutBuildings.count) remplacés \(replaced) "
                + "images \(frames) retard \(lateFrames) pire \(Int(longestFrame * 1000)) vers \(Int(longestFrameTime)) zoom \(Int(map.cameraState.zoom * 10))"
            try? await Task.sleep(for: .milliseconds(400))
        }
    }

    private static func isStill(_ a: CameraState, _ b: CameraState) -> Bool {
        abs(a.zoom - b.zoom) < 0.01 && abs(Angle.delta(from: a.bearing, to: b.bearing)) < 1
            && LocalPlane(origin: a.center).point(b.center).length < 3
    }

    @objc private func tick(_ link: CADisplayLink) {
        defer { wasAsking = isAsking }
        if let lastFrame, !wasAsking {
            let gap = link.timestamp - lastFrame
            frames += 1
            if gap > 0.05 { lateFrames += 1 }
            if gap > longestFrame { (longestFrame, longestFrameTime) = (gap, link.timestamp - start) }
        }
        if start == 0 { start = link.timestamp }
        lastFrame = link.timestamp
    }

    /// Empreintes au sol des immeubles qui doivent avoir un volume, avec leur place à l'écran.
    private func footprints(in area: CGRect, of map: MapboxMap) async -> [Double: CGRect] {
        var found: [Double: CGRect] = [:]
        for feature in await features(of: "building-footprints", in: area, of: map) {
            guard let id = feature.number, feature.properties?["extrude"] == .string("true"),
                  feature.properties?["underground"] == .string("false") else { continue }
            let corners: [CLLocationCoordinate2D] = switch feature.geometry {
            case .polygon(let polygon): polygon.coordinates.flatMap { $0 }
            case .multiPolygon(let polygons): polygons.coordinates.flatMap { $0.flatMap { $0 } }
            default: []
            }
            for point in map.points(for: corners) where UIScreen.main.bounds.contains(point) {
                let spot = CGRect(origin: point, size: CGSize(width: 1, height: 1))
                found[id] = found[id]?.union(spot) ?? spot
            }
        }
        return found
    }

    private func features(of layer: String, in area: CGRect, of map: MapboxMap) async -> [Feature] {
        await withCheckedContinuation { done in
            map.queryRenderedFeatures(with: area, options: RenderedQueryOptions(layerIds: [layer], filter: nil)) { result in
                done.resume(returning: ((try? result.get()) ?? []).map(\.queriedFeature.feature))
            }
        }
    }
}

private extension Feature {
    var number: Double? { if case .number(let id)? = identifier { id } else { nil } }
}
#endif
