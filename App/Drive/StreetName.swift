import Foundation

enum StreetName {
    /// Numéro qu'on lit vraiment sur les panneaux : « N4 », « E411 », « I 5 ». Une bretelle ne porte souvent qu'un code
    /// d'inventaire, comme « A 004.466 », qui ne dit rien à personne.
    static func number(_ ref: String) -> String {
        let first = ref.components(separatedBy: ";").first?.trimmingCharacters(in: .whitespaces) ?? ""
        return first.range(of: #"^(\p{Lu}{1,3}[ -]?)?\d{1,4}\p{L}?$"#, options: .regularExpression) == nil ? "" : first
    }

    /// À Bruxelles, la carte donne les deux langues : « Avenue X – X-laan ». On garde celle de l'iPhone, ou la première.
    static func short(_ name: String, language: String? = Locale.preferredLanguages.first) -> String {
        let first = name.components(separatedBy: " / ").first ?? name
        let parts = [" – ", " - "].map { first.components(separatedBy: $0) }.first { $0.count == 2 }
        guard let parts, !parts.contains(where: \.isEmpty) else { return first }
        return language?.hasPrefix("nl") == true ? parts[1] : parts[0]
    }
}
