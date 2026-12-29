import SwiftUI

@main
struct RoadApp: App {
    @State private var route = DemoRoute.initial
    @State private var controller = DriveController(route: DemoRoute.initial)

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
                DriveScreen(controller: controller, route: $route)
                    .id(controller.route)
                    .onChange(of: route) { _, new in
                        controller.stop()
                        self.controller = DriveController(route: new)
                    }
            } else {
                ContentUnavailableView("Itinéraire illisible", systemImage: "map")
            }
        }
    }
}
