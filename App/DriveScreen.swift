import SwiftUI

struct DriveScreen: View {
    let controller: DriveController
    @Binding var trip: Trip
    let location: LocationSource
    let garage: Garage

    @State private var isGarageOpen = false
    @State private var areSettingsOpen = false

    var body: some View {
        ThemedMap(controller: controller)
            .overlay { if controller.isOpening { OpeningVeil().transition(.opacity) } }
            .animation(.easeInOut(duration: 0.6), value: controller.isOpening)
            .task { await controller.open() }
            .overlay { MapTouches(controller: controller).ignoresSafeArea() }
            .overlay(alignment: .bottomTrailing) { cameraButtons }
            .overlay(alignment: .bottomLeading) { leadingButtons }
            .overlay(alignment: .bottom) { if !controller.isLive { playButton } }
            .overlay(alignment: .top) { if controller.isLive { LocationNotice(status: location.status) } }
            .preferredColorScheme(MapTheme.onScreen.isDark ? .dark : .light)
            .sheet(isPresented: $isGarageOpen) { GarageScreen(garage: garage) }
            .sheet(isPresented: $areSettingsOpen) { SettingsScreen() }
            .onDisappear { controller.stop() }
            .onChange(of: garage.style) { _, style in controller.style = style }
            #if DEBUG
            .overlay(alignment: .top) {
                if UserDefaults.standard.bool(forKey: "controle") {
                    Text(controller.audit.report).font(.system(size: 6)).foregroundStyle(.white.opacity(0.5))
                        .allowsHitTesting(false)
                        .accessibilityIdentifier("controle-ville")
                }
            }
            .task {
                // Options de lancement : « -autoplay YES », « -skip 600 » (secondes), « -zoomout 2 »,
                // « -blend 0.5 » (transition figée), « -flat YES » (carte à plat),
                // « -controle YES » (surveille les immeubles, voir `CityAudit`).
                let options = UserDefaults.standard
                controller.zoomOut = options.double(forKey: "zoomout")
                controller.skip(options.double(forKey: "skip"))
                if options.bool(forKey: "flat") { controller.toggle3D() }
                if options.object(forKey: "blend") != nil { controller.freeze(blend: options.double(forKey: "blend")) }
                if options.bool(forKey: "autoplay") { controller.play() }
                isGarageOpen = options.bool(forKey: "garage")
                areSettingsOpen = options.bool(forKey: "reglages")
            }
            #endif
    }

    private var cameraButtons: some View {
        VStack(spacing: 10) {
            if controller.canRecenter {
                Button(action: controller.recenter) { Image(systemName: "location.fill").modifier(RoundControl()) }
                    .accessibilityLabel("Recentrer sur la voiture")
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
            Button(action: controller.toggle3D) { Text(controller.is3D ? "2D" : "3D").modifier(RoundControl()) }
                .accessibilityLabel(controller.is3D ? "Passer en 2D" : "Passer en 3D")
        }
        .buttonStyle(QuietButton())
        .animation(.snappy(duration: 0.25), value: controller.canRecenter)
        .padding(.trailing, 16)
        .padding(.bottom, 34)
    }

    private var leadingButtons: some View {
        VStack(spacing: 10) {
            Button { areSettingsOpen = true } label: { Image(systemName: "gearshape.fill").modifier(RoundControl()) }
                .accessibilityLabel("Réglages")
            Button {
                controller.pause()
                isGarageOpen = true
            } label: {
                Image(systemName: "car.fill").modifier(RoundControl())
            }
            .accessibilityLabel("Garage")
            placeMenu
        }
        .buttonStyle(QuietButton())
        .padding(.leading, 16)
        .padding(.bottom, 34)
    }

    private var placeMenu: some View {
        TripMenu(trip: $trip) { Image(systemName: controller.isLive ? "location.north.fill" : "map.fill").modifier(RoundControl()) }
            .accessibilityLabel("Changer de lieu")
    }

    private var playButton: some View {
        Button(action: controller.toggle) {
            Image(systemName: controller.isPlaying ? "pause.fill" : "play.fill").modifier(RoundControl())
        }
        .buttonStyle(QuietButton())
        .accessibilityLabel(controller.isPlaying ? "Pause" : "Lecture")
        .padding(.bottom, 34)
    }
}

private struct RoundControl: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(.system(size: 17, weight: .bold, design: .rounded))
            .foregroundStyle(Color(uiColor: MapTheme.onScreen.controlText))
            .frame(width: 48, height: 48)
            .background(Color(uiColor: MapTheme.onScreen.control).opacity(0.88), in: Circle())
            .overlay(Circle().stroke(Color(uiColor: MapTheme.onScreen.controlText).opacity(0.14), lineWidth: 1))
    }
}

/// Nos boutons ont déjà leur propre forme : ce style évite qu'iOS en ajoute une autre par-dessus.
struct QuietButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.6 : 1)
    }
}
