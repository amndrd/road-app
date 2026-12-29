import SwiftUI

struct DriveScreen: View {
    let controller: DriveController
    let camera: CameraPreset

    @State private var zoomAtPinchStart: Double?

    var body: some View {
        // Vérifie chaque minute s'il faut passer du clair au sombre.
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let theme = MapTheme(isDay: isDay(at: context.date))
            DriveMapView(controller: controller, camera: camera, theme: theme)
                .overlay { Color.clear.contentShape(Rectangle()).gesture(pinch) }
                .overlay(alignment: .top) { TurnCard(info: controller.info).padding(.top, 8) }
                .overlay(alignment: .bottom) { DriveBar(controller: controller).padding(.bottom, 34) }
                .environment(\.colorScheme, theme.isDay ? .light : .dark)
                .preferredColorScheme(theme.isDay ? .light : .dark)
        }
        #if DEBUG
        .task {
            // Options de lancement : « -autoplay YES », « -skip 600 » (secondes), « -zoomout 2 », « -moment day|night ».
            let options = UserDefaults.standard
            controller.zoomOut = options.double(forKey: "zoomout")
            controller.skip(options.double(forKey: "skip"))
            if options.bool(forKey: "autoplay") { controller.play() }
        }
        #endif
    }

    private var pinch: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                let start = zoomAtPinchStart ?? controller.zoomOut
                zoomAtPinchStart = start
                controller.zoomOut = min(max(start - log2(Double(value.magnification)), 0), DriveController.maxZoomOut)
            }
            .onEnded { _ in zoomAtPinchStart = nil }
    }

    private func isDay(at date: Date) -> Bool {
        #if DEBUG
        if let moment = UserDefaults.standard.string(forKey: "moment") { return moment == "day" }
        #endif
        return Daylight.isDay(at: controller.start.car.coordinate, date: date)
    }
}

private struct TurnCard: View {
    let info: DriveInfo

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: info.nextTurn.symbol)
                .font(.system(size: 28, weight: .semibold))
                .frame(width: 36)
            VStack(alignment: .leading, spacing: 1) {
                Text(info.distanceText)
                    .font(.title2.weight(.semibold))
                    .monospacedDigit()
                Text(info.nextTurn == .arrival ? "Arrivée" : info.nextStreet)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .padding(.horizontal, 16)
        .accessibilityElement(children: .combine)
    }
}

private struct DriveBar: View {
    let controller: DriveController

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 1) {
                Text(controller.info.street)
                    .font(.headline)
                    .lineLimit(1)
                Text("Encore \(Double(controller.info.hundredsOfMetersLeft) / 10, format: .number.precision(.fractionLength(1))) km")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Spacer(minLength: 0)
            Button(action: controller.toggle) {
                Image(systemName: controller.isPlaying ? "pause.fill" : "play.fill")
                    .font(.title3)
                    .foregroundStyle(.white)
                    .frame(width: 50, height: 50)
                    .background(Color(uiColor: MapTheme.accent), in: Circle())
            }
            .accessibilityLabel(controller.isPlaying ? "Pause" : "Lecture")
        }
        .padding(.leading, 20)
        .padding(.trailing, 10)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .padding(.horizontal, 16)
    }
}

private extension DriveInfo {
    var distanceText: String {
        metersToTurn < 1000
            ? "\(metersToTurn) m"
            : "\((Double(metersToTurn) / 1000).formatted(.number.precision(.fractionLength(1)))) km"
    }
}

private extension RouteStep.Turn {
    var symbol: String {
        switch self {
        case .left: "arrow.turn.up.left"
        case .right: "arrow.turn.up.right"
        case .slightLeft: "arrow.up.left"
        case .slightRight: "arrow.up.right"
        case .roundabout: "arrow.counterclockwise"
        case .straight: "arrow.up"
        case .arrival: "mappin"
        }
    }
}
