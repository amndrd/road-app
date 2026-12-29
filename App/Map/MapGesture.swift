import CoreGraphics
import Foundation

/// Traduit les doigts en mouvements de carte, une fois par image, avec l'élan après le lâcher.
/// Ne dépend ni de Mapbox ni de l'interface, donc testable.
struct MapGesture {
    struct Step: Equatable {
        enum Kind { case drag, pinch, tilt, tap }
        var kind: Kind
        var from: CGPoint
        var to: CGPoint
        /// Niveaux de zoom gagnés.
        var zoom = 0.0
        /// Rotation des doigts, en degrés, dans le sens des aiguilles d'une montre.
        var rotation = 0.0
        /// Inclinaison en degrés : positive vers l'horizon.
        var tilt = 0.0
    }

    struct Finger: Equatable {
        var id: Int
        var position: CGPoint
    }

    private enum Mode { case idle, waiting, drag, quickZoom, pinch, tilt }

    private static let dragThreshold = 6.0
    private static let rotationThreshold = 8.0
    /// Même freinage que les listes d'iOS : la vitesse garde 99,8 % par milliseconde.
    private static let dragBrake = 0.5
    private static let pinchBrake = 0.12

    private var mode = Mode.idle
    private var fingers: [Finger] = []
    private var origin: [Finger] = []
    private var isDoubleTap = false
    private var mostFingers = 0
    private var hasMoved = false
    private var age = 0.0
    private var turns = false
    private var unusedRotation = 0.0

    // Vitesses par seconde, reprises par l'élan.
    private var velocity = CGVector.zero
    private var zoomSpeed = 0.0
    private var rotationSpeed = 0.0
    private var anchor = CGPoint.zero
    private var glide = Step.Kind.drag
    private var pendingZoom = 0.0

    var isActive: Bool {
        !fingers.isEmpty || pendingZoom != 0 || velocity != .zero || zoomSpeed != 0 || rotationSpeed != 0
    }

    /// Poser un doigt arrête l'élan, comme sur une vraie carte.
    mutating func touch(_ now: [Finger], tapCount: Int) {
        if fingers.isEmpty {
            hasMoved = false
            mostFingers = 0
            age = 0
        }
        stop()
        isDoubleTap = tapCount >= 2 && now.count == 1
        mostFingers = max(mostFingers, now.count)
        rebase(now)
        mode = .waiting
    }

    /// Un doigt se lève. Le dernier déclenche l'élan, ou un zoom si c'était un simple appui.
    mutating func lift(_ remaining: [Finger], cancelled: Bool = false) {
        let last = fingers
        if cancelled { stop() }
        rebase(remaining)
        guard remaining.isEmpty else {
            // Le doigt restant garde l'élan du pincement jusqu'à ce qu'il bouge à son tour.
            mode = .waiting
            return
        }
        mode = .idle
        if !hasMoved, !cancelled, age < 0.3, let point = last.first?.position {
            if mostFingers == 2 { pendingZoom = -1 } else if isDoubleTap { pendingZoom = 1 }
            anchor = point
        }
        if hypot(velocity.dx, velocity.dy) < 60 { velocity = .zero }
        if abs(zoomSpeed) < 0.3 { zoomSpeed = 0 }
        if abs(rotationSpeed) < 15 { rotationSpeed = 0 }
    }

    /// Mouvement à appliquer pour cette image.
    mutating func advance(to now: [Finger], by dt: TimeInterval) -> Step? {
        guard dt > 0 else { return nil }
        age += dt
        guard !fingers.isEmpty else { return coast(dt) }
        guard now.map(\.id) == fingers.map(\.id) else {
            rebase(now)
            return nil
        }
        if mode == .waiting { decide(now) }
        defer { if mode != .waiting { fingers = now } }
        switch mode {
        case .idle, .waiting: return nil
        case .drag:
            let step = Step(kind: .drag, from: fingers[0].position, to: now[0].position)
            measure(step, dt)
            return step.from == step.to ? nil : step
        case .quickZoom:
            let step = Step(kind: .pinch, from: anchor, to: anchor, zoom: (now[0].position.y - fingers[0].position.y) / 110)
            measure(step, dt)
            return step.zoom == 0 ? nil : step
        case .tilt:
            let a = Self.middle(fingers), b = Self.middle(now)
            return a.y == b.y ? nil : Step(kind: .tilt, from: b, to: b, tilt: (a.y - b.y) / 3)
        case .pinch:
            var step = Step(kind: .pinch, from: Self.middle(fingers), to: Self.middle(now),
                            zoom: log2(max(Self.spread(now), 1) / max(Self.spread(fingers), 1)))
            let turn = Self.turn(from: fingers, to: now)
            if turns {
                step.rotation = turn
            } else {
                // Un zoom fait toujours un peu tourner les doigts : on attend un vrai geste.
                unusedRotation += turn
                turns = abs(unusedRotation) > Self.rotationThreshold
            }
            measure(step, dt)
            return step.from == step.to && step.zoom == 0 && step.rotation == 0 ? nil : step
        }
    }

    mutating func stop() {
        velocity = .zero
        zoomSpeed = 0
        rotationSpeed = 0
        pendingZoom = 0
    }

    // MARK: Détails

    private mutating func rebase(_ now: [Finger]) {
        fingers = now
        origin = now
        turns = false
        unusedRotation = 0
    }

    private mutating func decide(_ now: [Finger]) {
        if now.count == 1 {
            let move = now[0].position - origin[0].position
            guard hypot(move.dx, move.dy) > Self.dragThreshold else { return }
            mode = isDoubleTap ? .quickZoom : .drag
            anchor = origin[0].position
        } else {
            let moves = zip(origin, now).map { $1.position - $0.position }
            let zoom = abs(log2(max(Self.spread(now), 1) / max(Self.spread(origin), 1)))
            let centre = Self.middle(now) - Self.middle(origin)
            let line = now[1].position - now[0].position
            if zoom > 0.05 || abs(Self.turn(from: origin, to: now)) > 5 {
                mode = .pinch
            } else if abs(centre.dy) > 12, abs(centre.dy) > 2 * abs(centre.dx), abs(line.dx) > abs(line.dy),
                      moves.allSatisfy({ $0.dy * centre.dy > 0 && abs($0.dy) > 6 }) {
                mode = .tilt
            } else if hypot(centre.dx, centre.dy) > 18 {
                mode = .pinch
            } else {
                return
            }
        }
        stop()
        // On repart d'ici : le seuil ne doit pas faire sauter la carte.
        fingers = now
        hasMoved = true
    }

    private mutating func measure(_ step: Step, _ dt: TimeInterval) {
        let k = 1 - exp(-dt / 0.035)
        velocity.dx += ((step.to.x - step.from.x) / dt - velocity.dx) * k
        velocity.dy += ((step.to.y - step.from.y) / dt - velocity.dy) * k
        zoomSpeed += (step.zoom / dt - zoomSpeed) * k
        rotationSpeed += (step.rotation / dt - rotationSpeed) * k
        anchor = step.to
        glide = step.kind
    }

    private mutating func coast(_ dt: TimeInterval) -> Step? {
        if pendingZoom != 0 {
            let part = abs(pendingZoom) < 0.004 ? pendingZoom : pendingZoom * (1 - exp(-dt / 0.09))
            pendingZoom -= part
            return Step(kind: .tap, from: anchor, to: anchor, zoom: part)
        }
        guard isActive else { return nil }
        // Distance exacte parcourue pendant l'image, pour un élan identique quel que soit le rythme d'affichage.
        let slide = Self.dragBrake * (1 - exp(-dt / Self.dragBrake)), ease = Self.pinchBrake * (1 - exp(-dt / Self.pinchBrake))
        let travel = glide == .pinch ? ease : slide
        let step = Step(kind: glide, from: anchor, to: CGPoint(x: anchor.x + velocity.dx * travel, y: anchor.y + velocity.dy * travel),
                        zoom: zoomSpeed * ease, rotation: rotationSpeed * ease)
        let keep = exp(-dt / (glide == .pinch ? Self.pinchBrake : Self.dragBrake)), keepPinch = exp(-dt / Self.pinchBrake)
        velocity = CGVector(dx: velocity.dx * keep, dy: velocity.dy * keep)
        zoomSpeed *= keepPinch
        rotationSpeed *= keepPinch
        if hypot(velocity.dx, velocity.dy) < 8, abs(zoomSpeed) < 0.02, abs(rotationSpeed) < 1 { stop() }
        return step
    }

    private static func middle(_ f: [Finger]) -> CGPoint {
        CGPoint(x: (f[0].position.x + f[1].position.x) / 2, y: (f[0].position.y + f[1].position.y) / 2)
    }

    private static func spread(_ f: [Finger]) -> Double {
        let d = f[1].position - f[0].position
        return hypot(d.dx, d.dy)
    }

    private static func turn(from a: [Finger], to b: [Finger]) -> Double {
        let u = a[1].position - a[0].position, v = b[1].position - b[0].position
        return atan2(u.dx * v.dy - u.dy * v.dx, u.dx * v.dx + u.dy * v.dy) * 180 / .pi
    }
}

private func - (a: CGPoint, b: CGPoint) -> CGVector { CGVector(dx: a.x - b.x, dy: a.y - b.y) }
