import Foundation

/// Core text (errors and naming rules such as "- Copy"). The English source text is the key; translations live in Resources/<language>.lproj/Core.strings.
/// Without a translation, or outside the app bundle as in tests, the source text is used as is.
func CL(_ key: String) -> String {
    Bundle.main.localizedString(forKey: key, value: nil, table: "Core")
}

func CL(_ key: String, _ arguments: CVarArg...) -> String {
    String(format: CL(key), locale: Locale.current, arguments: arguments)
}
