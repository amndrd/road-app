import Foundation

enum StreetName {
    /// À Bruxelles, la carte donne les deux langues : « Avenue X – X-laan ». On garde celle de l'iPhone, ou la première.
    static func short(_ name: String, language: String? = Locale.preferredLanguages.first) -> String {
        let first = name.components(separatedBy: " / ").first ?? name
        let parts = [" – ", " - "].map { first.components(separatedBy: $0) }.first { $0.count == 2 }
        guard let parts, !parts.contains(where: \.isEmpty) else { return first }
        return language?.hasPrefix("nl") == true ? parts[1] : parts[0]
    }
}
