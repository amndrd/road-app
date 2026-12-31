import SwiftUI

/// Étiquettes et icônes posées sur la carte, dessinées en SwiftUI puis converties en images.
@MainActor
enum MapBadges {
    static func image(_ view: some View) -> UIImage {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 3
        return renderer.uiImage ?? UIImage()
    }

    /// Images déjà dessinées, par nom et par thème : la vue les redemande à chaque rafraîchissement.
    private static var drawn: [String: UIImage] = [:]

    private static func kept(_ name: String, _ theme: MapTheme, _ draw: () -> UIImage) -> UIImage {
        let key = name + theme.name
        if let known = drawn[key] { return known }
        let image = draw()
        drawn[key] = image
        return image
    }

    static func street(_ name: String, _ theme: MapTheme) -> UIImage {
        image(Text(name)
            .font(.system(size: 17, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(Color(uiColor: theme.currentStreet), in: Capsule())
            .fixedSize())
    }

    static func turn(_ name: String, _ theme: MapTheme) -> UIImage {
        image(Text(name)
            .font(.system(size: 16, weight: .semibold, design: .rounded))
            .foregroundStyle(Color(uiColor: theme.turnBubbleText))
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .padding(.bottom, 9)
            .background(Bubble().fill(Color(uiColor: theme.turnBubble)))
            .overlay(Bubble().stroke(.white.opacity(0.85), lineWidth: 1.5))
            .padding(1)
            .fixedSize())
    }

    /// Repère discret, dans les teintes du texte de la carte.
    static func place(_ place: MapPlace, _ theme: MapTheme) -> UIImage { kept(place.image, theme) { image(
        Image(systemName: place.symbol)
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(Color(uiColor: theme.ground))
            .frame(width: 20, height: 20)
            .background(Color(uiColor: theme.placeText.mixed(with: theme.ground, 0.25)), in: Circle())) } }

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

    static func park(_ theme: MapTheme) -> UIImage { kept("park", theme) { image(
        Image(systemName: "tree.fill")
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(Color(uiColor: theme.ground))
            .frame(width: 22, height: 22)
            .background(Color(uiColor: theme.parkText), in: Circle())) } }

    /// Fond extensible des noms de rues transversales.
    static func sideStreet(_ theme: MapTheme) -> UIImage { kept("side-street", theme) {
        let shape = RoundedRectangle(cornerRadius: 5, style: .continuous)
        return image(shape.fill(Color(uiColor: theme.sideStreet))
            .overlay(shape.strokeBorder(Color(uiColor: theme.sideStreetEdge), lineWidth: 1))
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
    static func glow(_ theme: MapTheme) -> UIImage { kept("glow", theme) { image(
        RadialGradient(colors: [Color(uiColor: theme.glow), Color(uiColor: theme.glow).opacity(0)],
                       center: .center, startRadius: 14, endRadius: 62)
            .frame(width: 124, height: 124)) } }

    static func puck(_ theme: MapTheme) -> UIImage { kept("puck", theme) { image(
        Image(systemName: "location.north.fill")
            .font(.system(size: 26, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 54, height: 54)
            .background(Color(uiColor: theme.puck), in: Circle())) } }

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
