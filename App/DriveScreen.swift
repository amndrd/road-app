import SwiftUI

struct DriveScreen: View {
    let controller: DriveController
    @Binding var route: DemoRoute

    @State private var zoomAtPinchStart: Double?

    var body: some View {
        DriveMapView(controller: controller)
            .simultaneousGesture(DragGesture(minimumDistance: 8).onChanged { _ in
                if zoomAtPinchStart == nil { controller.releaseCamera() }
            })
            .simultaneousGesture(RotateGesture(minimumAngleDelta: .degrees(12)).onChanged { _ in
                controller.releaseCamera()
            })
            .simultaneousGesture(pinch)
            .overlay(alignment: .bottomTrailing) { cameraButtons }
            .overlay(alignment: .bottomLeading) { placeMenu }
            .overlay(alignment: .bottom) { playButton }
            .preferredColorScheme(.dark)
            #if DEBUG
            .task {
                // Options de lancement : « -autoplay YES », « -skip 600 » (secondes), « -zoomout 2 »,
                // « -blend 0.5 » (transition figée), « -flat YES » (carte à plat).
                let options = UserDefaults.standard
                controller.zoomOut = options.double(forKey: "zoomout")
                controller.skip(options.double(forKey: "skip"))
                if options.bool(forKey: "flat") { controller.toggle3D() }
                if options.object(forKey: "blend") != nil { controller.freeze(blend: options.double(forKey: "blend")) }
                if options.bool(forKey: "autoplay") { controller.play() }
            }
            #endif
    }

    /// Pendant le suivi, pincer change seulement la distance : la caméra reste derrière la voiture.
    private var pinch: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                guard controller.isFollowing else { return }
                let start = zoomAtPinchStart ?? controller.zoomOut
                zoomAtPinchStart = start
                controller.zoomOut = start - log2(Double(value.magnification))
            }
            .onEnded { _ in zoomAtPinchStart = nil }
    }

    private var cameraButtons: some View {
        VStack(spacing: 10) {
            if !controller.isFollowing {
                Button(action: controller.recenter) { Image(systemName: "location.fill").modifier(RoundControl()) }
                    .accessibilityLabel("Recentrer sur la voiture")
            }
            Button(action: controller.toggle3D) { Text(controller.is3D ? "2D" : "3D").modifier(RoundControl()) }
                .accessibilityLabel(controller.is3D ? "Passer en 2D" : "Passer en 3D")
        }
        .padding(.trailing, 16)
        .padding(.bottom, 34)
    }

    private var placeMenu: some View {
        Menu {
            Picker("Lieu", selection: $route) {
                ForEach(DemoRoute.allCases) { Text($0.title).tag($0) }
            }
        } label: {
            Image(systemName: "map.fill").modifier(RoundControl())
        }
        .accessibilityLabel("Changer de lieu")
        .padding(.leading, 16)
        .padding(.bottom, 34)
    }

    private var playButton: some View {
        Button(action: controller.toggle) {
            Image(systemName: controller.isPlaying ? "pause.fill" : "play.fill").modifier(RoundControl())
        }
        .accessibilityLabel(controller.isPlaying ? "Pause" : "Lecture")
        .padding(.bottom, 34)
    }
}

private struct RoundControl: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(.system(size: 17, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: 48, height: 48)
            .background(Color(uiColor: MapTheme.ground).opacity(0.88), in: Circle())
            .overlay(Circle().stroke(.white.opacity(0.14), lineWidth: 1))
    }
}
