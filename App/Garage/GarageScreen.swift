import SwiftUI

/// Choix de la voiture et de ses couleurs.
struct GarageScreen: View {
    let garage: Garage
    @State private var draft: CarStyle
    @State private var category: CarModel.Category
    @Environment(\.dismiss) private var dismiss

    init(garage: Garage) {
        self.garage = garage
        _draft = State(initialValue: garage.style)
        _category = State(initialValue: garage.style.model.category)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                CarPreview(style: draft)
                    .frame(maxHeight: .infinity)
                    .accessibilityLabel("Aperçu : \(draft.model.name)")
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        Picker("Catégorie", selection: $category) {
                            ForEach(CarModel.Category.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        models
                        ColorRow(title: "Carrosserie", colors: CarStyle.paints, selection: Binding { draft.paint } set: { draft.paint = $0 ?? draft.paint })
                        ColorRow(title: "Bandes et toit", colors: CarStyle.accents, selection: $draft.accent, allowsNone: true)
                        ColorRow(title: "Jantes", colors: CarStyle.rimColors, selection: Binding { draft.rims } set: { draft.rims = $0 ?? draft.rims })
                        credits
                    }
                    .padding(20)
                }
                .frame(height: 340)
                chooseButton
            }
            .background(Color(uiColor: MapTheme.current.ground))
            .navigationTitle(draft.model.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } }
            }
        }
        .preferredColorScheme(MapTheme.current.isDark ? .dark : .light)
        .tint(Color(uiColor: MapTheme.current.route))
    }

    private var models: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(CarModel.all.filter { $0.category == category }) { model in
                    let isSelected = draft.modelID == model.id
                    Button(model.name) { draft.modelID = model.id }
                        .font(.system(.subheadline, design: .rounded, weight: .semibold))
                        .foregroundStyle(isSelected ? Color(uiColor: MapTheme.current.onAccent) : .primary)
                        .padding(.horizontal, 16)
                        .frame(height: 44)
                        .background(isSelected ? Color(uiColor: MapTheme.current.route) : .primary.opacity(0.08), in: Capsule())
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
        }
    }

    private var chooseButton: some View {
        VStack(spacing: 8) {
            if !draft.model.isDrivable {
                Text("Réservée au futur mode Course, sur circuit fermé.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Button {
                garage.style = draft
                dismiss()
            } label: {
                Text("Choisir cette voiture")
                    .font(.system(.headline, design: .rounded))
                    .foregroundStyle(Color(uiColor: MapTheme.current.onAccent))
                    .frame(maxWidth: .infinity, minHeight: 34)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .disabled(!draft.model.isDrivable)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    /// Mention demandée par les licences des modèles.
    private var credits: some View {
        Text("""
            Modèles 3D modifiés : [Asset of low-poly cars, 1](https://sketchfab.com/3d-models/asset-of-low-poly-cars-9ecf9b46cd5f4ce483feed56116599f2) \
            et [2](https://sketchfab.com/3d-models/asset-of-low-poly-cars-part-2-55e75735c7144234b7016d0f7fa50dd4) par Qualix_studio \
            ([CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)). « Classique » : \
            [Low Poly Car](https://sketchfab.com/3d-models/low-poly-car-93971323324243468f24d7da9d18f617) par Creative Mango \
            ([CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/)).
            """)
            .font(.caption)
            .foregroundStyle(.secondary)
    }
}

private struct ColorRow: View {
    let title: String
    let colors: [Int]
    @Binding var selection: Int?
    var allowsNone = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(.subheadline, design: .rounded, weight: .semibold))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ColorPicker(title, selection: custom, supportsOpacity: false)
                        .labelsHidden()
                        .frame(width: 44, height: 44)
                    if allowsNone {
                        swatch(nil) { Image(systemName: "nosign").font(.title2).foregroundStyle(.secondary) }
                            .accessibilityLabel("\(title) : aucune")
                    }
                    ForEach(Array(colors.enumerated()), id: \.element) { index, color in
                        swatch(color) { Circle().fill(Color(uiColor: UIColor(hex: color))) }
                            .accessibilityLabel("\(title), couleur \(index + 1)")
                    }
                }
            }
        }
    }

    private func swatch(_ color: Int?, @ViewBuilder _ content: () -> some View) -> some View {
        Button { selection = color } label: {
            content()
                .frame(width: 34, height: 34)
                .padding(3)
                .overlay(Circle().stroke(selection == color ? Color(uiColor: MapTheme.current.route) : .primary.opacity(0.15),
                                         lineWidth: selection == color ? 3 : 1))
                .frame(width: 44, height: 44)
        }
        .accessibilityAddTraits(selection == color ? .isSelected : [])
    }

    private var custom: Binding<Color> {
        Binding { Color(uiColor: UIColor(hex: selection ?? 0x14171D)) } set: { selection = UIColor($0).hex }
    }
}
