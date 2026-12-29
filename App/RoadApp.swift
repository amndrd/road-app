import SwiftUI

@main
struct RoadApp: App {
    private static let route = DemoRoute.current
    @State private var controller = RoutePath.load(named: route.rawValue).map {
        DriveController(path: $0, cruise: route.cruise)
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
                DriveScreen(controller: controller, camera: Self.route == .brussels ? .city : .open)
            } else {
                ContentUnavailableView("Itinéraire illisible", systemImage: "map")
            }
        }
    }
}
