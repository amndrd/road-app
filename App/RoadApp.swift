import SwiftUI

@main
struct RoadApp: App {
    @State private var route = DemoRoute.initial
    @State private var garage: Garage
    @State private var controller: DriveController?

    init() {
        let garage = Garage()
        _garage = State(initialValue: garage)
        _controller = State(initialValue: DriveController(route: .initial, style: garage.style))
    }

    private var hasToken: Bool {
        (Bundle.main.object(forInfoDictionaryKey: "MBXAccessToken") as? String)?.hasPrefix("pk.") == true
    }

    var body: some Scene {
        WindowGroup {
            if !hasToken {
                ContentUnavailableView("Clé Mapbox manquante",
                                       systemImage: "key",
                                       description: Text("Ajoutez votre clé publique dans Config/Secrets.xcconfig, puis relancez l'app."))
            } else if let controller {
                DriveScreen(controller: controller, route: $route, garage: garage)
                    .id(controller.route)
                    .onChange(of: route) { _, new in
                        controller.stop()
                        self.controller = DriveController(route: new, style: garage.style)
                    }
            } else {
                ContentUnavailableView("Itinéraire illisible", systemImage: "map")
            }
        }
    }
}
