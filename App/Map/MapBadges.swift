import SwiftUI

/// Étiquettes et icônes posées sur la carte, dessinées en SwiftUI puis converties en images.
@MainActor
enum MapBadges {
    static func image(_ view: some View) -> UIImage {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 3
        return renderer.uiImage ?? UIImage()
    }

    /// Images déjà dessinées, avec le thème pour lequel elles l'ont été : la vue les redemande à chaque rafraîchissement.
    private static var drawn: [String: (theme: String, image: UIImage)] = [:]

    private static func kept(_ name: String, _ draw: () -> UIImage) -> UIImage {
        if let known = drawn[name], known.theme == MapTheme.current.name { return known.image }
        let image = draw()
        drawn[name] = (MapTheme.current.name, image)
        return image
    }

    static func street(_ name: String) -> UIImage {
        image(Text(name)
            .font(.system(size: 17, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(Color(uiColor: MapTheme.current.currentStreet), in: Capsule())
            .fixedSize())
    }

    static func turn(_ name: String) -> UIImage {
        image(Text(name)
            .font(.system(size: 16, weight: .semibold, design: .rounded))
            .foregroundStyle(Color(uiColor: MapTheme.current.turnBubbleText))
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .padding(.bottom, 9)
            .background(Bubble().fill(Color(uiColor: MapTheme.current.turnBubble)))
            .overlay(Bubble().stroke(.white.opacity(0.85), lineWidth: 1.5))
            .padding(1)
            .fixedSize())
    }

    static let signal = image(
        VStack(spacing: 2) {
            Circle().fill(Color(red: 0.93, green: 0.27, blue: 0.24)).frame(width: 7, height: 7)
            Circle().fill(Color(red: 0.98, green: 0.78, blue: 0.22)).frame(width: 7, height: 7)
            Circle().fill(Color(red: 0.24, green: 0.75, blue: 0.45)).frame(width: 7, height: 7)
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 5)
        .background(Color(red: 0.13, green: 0.14, blue: 0.2), in: Capsule())
        .padding(2)
        .background(.white, in: Capsule()))

    static let speedCamera = image(
        Image(systemName: "camera.fill")
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 28, height: 28)
            .background(Color(red: 0.95, green: 0.45, blue: 0.2), in: Circle())
            .padding(2)
            .background(.white, in: Circle()))

    static var park: UIImage { kept("park") { image(
        Image(systemName: "tree.fill")
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(Color(uiColor: MapTheme.current.ground))
            .frame(width: 22, height: 22)
            .background(Color(uiColor: MapTheme.current.parkText), in: Circle())) } }

    /// Fond extensible des noms de rues transversales.
    static var sideStreet: UIImage { kept("side-street") {
        let shape = RoundedRectangle(cornerRadius: 5, style: .continuous)
        return image(shape.fill(Color(uiColor: MapTheme.current.sideStreet))
            .overlay(shape.strokeBorder(Color(uiColor: MapTheme.current.sideStreetEdge), lineWidth: 1))
            .frame(width: 24, height: 20))
            .resizableImage(withCapInsets: UIEdgeInsets(top: 7, left: 7, bottom: 7, right: 7))
    } }

    static let destination = image(
        Image(systemName: "mappin")
            .font(.system(size: 22, weight: .heavy))
            .foregroundStyle(.white)
            .frame(width: 40, height: 40)
            .background(Color(red: 0.92, green: 0.26, blue: 0.24), in: Circle())
            .overlay(Circle().stroke(.white, lineWidth: 2))
            .padding(2))

    /// Halo clair au sol, sous la voiture.
    static var glow: UIImage { kept("glow") { image(
        RadialGradient(colors: [Color(uiColor: MapTheme.current.glow), Color(uiColor: MapTheme.current.glow).opacity(0)],
                       center: .center, startRadius: 14, endRadius: 62)
            .frame(width: 124, height: 124)) } }

    static var puck: UIImage { kept("puck") { image(
        Image(systemName: "location.north.fill")
            .font(.system(size: 26, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 54, height: 54)
            .background(Color(uiColor: MapTheme.current.puck), in: Circle())) } }

    /// Bulle dont la pointe, en bas à gauche, touche le virage.
    private struct Bubble: Shape {
        func path(in rect: CGRect) -> Path {
            let body = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height - 9)
            var tail = Path()
            tail.move(to: CGPoint(x: body.minX, y: body.maxY - 12))
            tail.addLine(to: CGPoint(x: body.minX, y: rect.maxY))
            tail.addLine(to: CGPoint(x: body.minX + 13, y: body.maxY - 1))
            tail.closeSubpath()
            return Path(roundedRect: body, cornerRadius: 8, style: .continuous).union(tail)
        }
    }
}
