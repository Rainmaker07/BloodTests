import Foundation

/// A text of the app in the phone's language. The German texts are in de.lproj/Localizable.strings.
/// SwiftUI does the same by itself for a plain text inside `Text("...")`.
func tr(_ key: String.LocalizationValue) -> String { String(localized: key) }

enum AppLanguage {
    static let isGerman = Bundle.main.preferredLocalizations.first?.hasPrefix("de") == true
}

extension String {
    /// "Low iron stores" becomes "low iron stores", but "LDL" stays as it is.
    var lowercasedFirst: String { dropFirst().first?.isLowercase == true ? prefix(1).lowercased() + dropFirst() : self }

    /// For a title that starts with a noun. German keeps its capital letter.
    var asNoun: String { AppLanguage.isGerman ? self : lowercasedFirst }
}
