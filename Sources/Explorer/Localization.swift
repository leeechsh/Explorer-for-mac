import Foundation

/// UI text. The English source text is the key; translations live in Resources/<language>.lproj/Localizable.strings.
/// Without a translation, or when running outside the bundle, the English source text is used as is.
func L(_ key: String) -> String {
    Bundle.main.localizedString(forKey: key, value: nil, table: nil)
}

/// Formatted text. Put placeholders such as %@ and %d in the key. Translations reorder them with %1$@ and the like.
func L(_ key: String, _ arguments: CVarArg...) -> String {
    String(format: L(key), locale: Locale.current, arguments: arguments)
}

/// Item count text. A separate key for one item keeps English singular and plural right ("1 item" / "16 items").
func L(count: Int) -> String {
    count == 1 ? L("1 item") : L("%d items", count)
}

enum AppLanguage {
    /// Language code the bundle picked from the system language settings. Without a table the key "__language__" comes back unchanged.
    static let code: String = {
        let value = Bundle.main.localizedString(forKey: "__language__", value: nil, table: nil)
        return value == "__language__" ? "en" : value
    }()
}
