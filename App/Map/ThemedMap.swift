import SwiftUI

/// La carte, et son passage d'un thème à l'autre. La nouvelle carte se prépare sous l'ancienne, qui s'efface ensuite :
/// la voiture ne s'arrête pas et l'écran ne devient jamais vide.
struct ThemedMap: View {
    let controller: DriveController
    @State private var shown = MapTheme.current
    @State private var next: MapTheme?
    @State private var nextIsReady = false
    @State private var isFading = false

    private static let fade = 0.9

    private var maps: [MapTheme] { [next, shown].compactMap { $0 } }

    var body: some View {
        ZStack {
            ForEach(maps, id: \.name) { theme in
                DriveMapView(controller: controller, theme: theme) { scene in
                    if theme.name == shown.name { return controller.scene = scene }
                    controller.nextScene = scene
                    nextIsReady = true
                }
                .opacity(isFading && theme.name == shown.name ? 0 : 1)
                .zIndex(theme.name == shown.name ? 1 : 0)
            }
        }
        .onAppear { Appearance.shared.onScreen = shown }
        .onChange(of: MapTheme.current.name) { prepare() }
        // Laisse à la ville le temps de se dessiner avant de la montrer.
        .task(id: nextIsReady ? next?.name : nil) {
            guard nextIsReady, next != nil else { return }
            for _ in 0..<50 where !Task.isCancelled && controller.nextScene?.isReady != true { try? await Task.sleep(for: .milliseconds(100)) }
            guard !Task.isCancelled, let coming = next else { return }
            withAnimation(.easeInOut(duration: Self.fade)) {
                isFading = true
                Appearance.shared.onScreen = coming // les boutons changent avec la carte
            }
            try? await Task.sleep(for: .seconds(Self.fade + 0.05))
            guard !Task.isCancelled, let theme = next else { return }
            (controller.scene, controller.nextScene) = (controller.nextScene, nil)
            (shown, next, nextIsReady, isFading) = (theme, nil, false, false)
            // Un autre choix a pu être fait pendant le fondu.
            prepare()
        }
    }

    private func prepare() {
        let wanted = MapTheme.current
        guard !isFading, wanted.name != next?.name else { return }
        controller.nextScene = nil
        nextIsReady = false
        next = wanted.name == shown.name ? nil : wanted
    }
}
