import SwiftUI

@main
struct RoadApp: App {
    @Environment(\.scenePhase) private var phase
    @State private var trip: Trip
    @State private var garage: Garage
    @State private var controller: DriveController?
    @State private var location = LocationSource()

    init() {
        // Par défaut, Mapbox récolte des statistiques, position comprise. On refuse avant d'ouvrir la carte ;
        // le bouton d'information de la carte permet toujours de changer d'avis.
        let store = UserDefaults.standard, statistics = "MGLMapboxMetricsEnabled"
        if store.object(forKey: statistics) == nil { store.set(false, forKey: statistics) }

        let garage = Garage(), trip = Trip.initial
        _garage = State(initialValue: garage)
        _trip = State(initialValue: trip)
        _controller = State(initialValue: Self.demo(trip, garage))
    }

    private static func demo(_ trip: Trip, _ garage: Garage) -> DriveController? {
        if case .demo(let route) = trip { DriveController(route: route, style: garage.style) } else { nil }
    }

    private var hasToken: Bool {
        (Bundle.main.object(forInfoDictionaryKey: "MBXAccessToken") as? String)?.hasPrefix("pk.") == true
    }

    var body: some Scene {
        WindowGroup {
            content
                .onChange(of: trip) { _, new in
                    new.remember()
                    controller?.stop()
                    controller = Self.demo(new, garage)
                    followLocation()
                }
                .onChange(of: phase, initial: true) {
                    followLocation()
                    Appearance.shared.update()
                }
                .task {
                    // Une minute de précision suffit pour le coucher du soleil.
                    while !Task.isCancelled {
                        try? await Task.sleep(for: .seconds(60))
                        Appearance.shared.update()
                    }
                }
        }
    }

    @ViewBuilder private var content: some View {
        if !hasToken {
            ContentUnavailableView("Clé Mapbox manquante",
                                   systemImage: "key",
                                   description: Text("Ajoutez votre clé publique dans Config/Secrets.xcconfig, puis relancez l'app."))
        } else if let controller {
            DriveScreen(controller: controller, trip: $trip, location: location, garage: garage)
                .id(controller.trip)
        } else if trip == .live {
            LocationWaitingScreen(status: location.status, trip: $trip)
        } else {
            ContentUnavailableView("Itinéraire illisible", systemImage: "map")
        }
    }

    /// Le GPS ne tourne que si l'on suit sa position et que l'app est à l'écran.
    private func followLocation() {
        guard trip == .live, phase != .background, hasToken else { return location.stop() }
        location.onReading = { reading in
            guard trip == .live else { return }
            Appearance.shared.place = reading.coordinate
            if let controller { controller.receive(reading) } else { controller = DriveController(live: reading, style: garage.style) }
        }
        location.start()
    }
}
