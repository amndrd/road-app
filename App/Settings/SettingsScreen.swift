import SwiftUI

/// Réglages de l'app. Le résultat se voit tout de suite sur la carte, derrière.
struct SettingsScreen: View {
    @Environment(\.dismiss) private var dismiss
    private let appearance = Appearance.shared

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    title("Apparence")
                    HStack(spacing: 12) {
                        ForEach(Appearance.Mode.allCases) { mode in
                            card(mode.title, isSelected: appearance.mode == mode) { appearance.mode = mode } preview: { preview(mode) }
                        }
                    }
                    note(explanation)
                    title("Style de carte").padding(.top, 10)
                    HStack(spacing: 10) {
                        ForEach(MapLook.allCases) { look in
                            card(look.title, isSelected: appearance.look == look) { appearance.look = look } preview: {
                                TinyMap(theme: look.theme(isDay: appearance.isDay))
                            }
                        }
                    }
                    note(appearance.look.summary)
                    title("Niveau de détail").padding(.top, 10)
                    Picker("Niveau de détail", selection: Bindable(appearance).detail) {
                        ForEach(MapDetail.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    note(appearance.detail.summary)
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            .background(Color(uiColor: MapTheme.current.ground))
            .navigationTitle("Réglages")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } }
            }
        }
        .presentationDetents([.height(600)])
        // La carte garde ses vraies couleurs derrière : on juge un style sans fermer les réglages.
        .presentationBackgroundInteraction(.enabled)
        .preferredColorScheme(MapTheme.current.isDark ? .dark : .light)
        .tint(Color(uiColor: MapTheme.current.route))
    }

    private var explanation: String {
        switch appearance.mode {
        case .automatic: "Claire le jour, sombre la nuit. Le lever et le coucher du soleil sont calculés sur votre iPhone."
        case .light: "Toujours claire, même la nuit."
        case .dark: "Toujours sombre, même en plein jour."
        }
    }

    private func title(_ text: String) -> some View { Text(text).font(.system(.headline, design: .rounded)) }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.system(.footnote, design: .rounded))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func card(_ title: String, isSelected: Bool, choose: @escaping () -> Void, @ViewBuilder preview: () -> some View) -> some View {
        Button(action: choose) {
            VStack(spacing: 6) {
                preview()
                    .frame(height: 78)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .padding(3)
                    .overlay(RoundedRectangle(cornerRadius: 17, style: .continuous)
                        .stroke(isSelected ? Color(uiColor: MapTheme.current.route) : .primary.opacity(0.12), lineWidth: isSelected ? 3 : 1))
                Text(title)
                    .font(.system(.subheadline, design: .rounded, weight: isSelected ? .bold : .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(QuietButton())
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder private func preview(_ mode: Appearance.Mode) -> some View {
        switch mode {
        case .light: TinyMap(theme: appearance.look.theme(isDay: true))
        case .dark: TinyMap(theme: appearance.look.theme(isDay: false))
        case .automatic:
            TinyMap(theme: appearance.look.theme(isDay: true))
                .overlay { TinyMap(theme: appearance.look.theme(isDay: false)).mask { HalfCut() } }
        }
    }
}

/// Moitié basse, coupée en diagonale.
private struct HalfCut: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.maxX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.closeSubpath()
        }
    }
}

/// Bout de ville miniature, dans les couleurs d'un thème.
private struct TinyMap: View {
    let theme: MapTheme

    var body: some View {
        Canvas { context, size in
            func color(_ value: UIColor) -> GraphicsContext.Shading { .color(Color(uiColor: value)) }
            func block(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> CGRect {
                CGRect(x: x * size.width, y: y * size.height, width: w * size.width, height: h * size.height)
            }
            context.fill(Path(CGRect(origin: .zero, size: size)), with: color(theme.land))
            context.fill(Path(roundedRect: block(0.66, 0.56, 0.5, 0.6), cornerRadius: 6), with: color(theme.lawn))
            context.fill(Path(block(0, 0.4, 1, 0.12)), with: color(theme.street))
            context.fill(Path(block(0.42, 0, 0.18, 1)), with: color(theme.street))
            // Immeubles : un mur, puis un toit décalé vers le haut.
            for (index, spot) in [(0.06, 0.1), (0.68, 0.08), (0.06, 0.62)].enumerated() {
                context.fill(Path(roundedRect: block(spot.0, spot.1, 0.28, 0.25), cornerRadius: 3), with: color(theme.buildings[index]))
                context.fill(Path(roundedRect: block(spot.0, spot.1 - 0.05, 0.28, 0.2), cornerRadius: 3), with: color(theme.roofs[index]))
            }
            context.fill(Path(block(0.48, 0, 0.06, 0.72)), with: color(theme.route))
            context.fill(Path(ellipseIn: CGRect(x: size.width * 0.51 - 7, y: size.height * 0.72 - 7, width: 14, height: 14)), with: .color(.white))
            context.fill(Path(ellipseIn: CGRect(x: size.width * 0.51 - 5, y: size.height * 0.72 - 5, width: 10, height: 10)), with: color(theme.puck))
        }
    }
}
