import SwiftUI

/// Choix entre la vraie position et les lieux de démonstration.
struct TripMenu<Content: View>: View {
    @Binding var trip: Trip
    @ViewBuilder let label: () -> Content

    var body: some View {
        Menu {
            Picker("Lieu", selection: $trip) {
                Label("Ma position", systemImage: "location.fill").tag(Trip.live)
                Divider()
                ForEach(DemoRoute.allCases) { Text($0.title).tag(Trip.demo($0)) }
            }
        } label: {
            label()
        }
    }
}

/// Petit message au-dessus de la carte, seulement quand le GPS a un souci.
struct LocationNotice: View {
    let status: LocationSource.Status

    private var text: String? {
        switch status {
        case .ready: nil
        case .searching: "Recherche du signal GPS"
        case .weak: "Signal GPS faible"
        case .lost: "Signal GPS perdu"
        case .denied, .approximate: "Position désactivée"
        }
    }

    var body: some View {
        ZStack {
            if let text {
                Label(text, systemImage: "location.slash.fill")
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color(uiColor: MapTheme.onScreen.controlText))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Color(uiColor: MapTheme.onScreen.control).opacity(0.9), in: Capsule())
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: text)
        .padding(.top, 8)
        .allowsHitTesting(false)
    }
}

/// Par-dessus la carte qui se prépare. Même allure que l'attente de la position : un seul écran, du lancement à la carte.
struct OpeningVeil: View {
    var body: some View {
        VStack(spacing: 20) {
            ProgressView().controlSize(.large)
            Text("Recherche de votre position").font(.system(.title3, design: .rounded, weight: .bold))
        }
        .foregroundStyle(Color(uiColor: MapTheme.current.controlText))
        .tint(Color(uiColor: MapTheme.current.currentStreet))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(uiColor: MapTheme.current.ground).ignoresSafeArea())
    }
}

/// Avant la première position : on attend, ou on explique ce qui manque.
struct LocationWaitingScreen: View {
    let status: LocationSource.Status
    @Binding var trip: Trip
    @Environment(\.openURL) private var openURL

    private var needsSettings: Bool { status == .denied || status == .approximate }

    var body: some View {
        VStack(spacing: 14) {
            if needsSettings {
                Image(systemName: "location.slash.fill").font(.system(size: 34))
            } else {
                ProgressView().controlSize(.large)
            }
            Text(title).font(.system(.title3, design: .rounded, weight: .bold)).padding(.top, 6)
            Text(message).font(.system(.subheadline, design: .rounded)).foregroundStyle(.secondary)
            if needsSettings {
                Button("Ouvrir les réglages") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                .foregroundStyle(.white)
                .buttonStyle(.borderedProminent)
                .padding(.top, 8)
            }
            TripMenu(trip: $trip) { Text("Choisir un lieu de démonstration").padding(8) }
        }
        .multilineTextAlignment(.center)
        .foregroundStyle(Color(uiColor: MapTheme.current.controlText))
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(uiColor: MapTheme.current.ground).ignoresSafeArea())
        .tint(Color(uiColor: MapTheme.current.currentStreet))
        .preferredColorScheme(MapTheme.current.isDark ? .dark : .light)
    }

    private var title: String {
        switch status {
        case .denied: "Position désactivée"
        case .approximate: "Position trop approximative"
        default: "Recherche de votre position"
        }
    }

    private var message: String {
        switch status {
        case .denied: "Autorisez la position pour voir votre voiture sur la carte. Elle n'est ni enregistrée ni partagée avec d'autres personnes."
        case .approximate: "Activez « Position exacte » pour que la voiture suive la bonne rue."
        default: "Le signal est meilleur dehors, avec une vue dégagée du ciel."
        }
    }
}
