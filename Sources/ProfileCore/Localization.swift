import Foundation

public enum L10n {
    // The app ships native .lproj directories. SwiftPM supplies a separate bundle for tests and CLI builds.
    static let resources: Bundle = Bundle.main.bundleIdentifier == "com.lucas.ProfileHop" ? .main : .module

    public static func text(_ key: String, _ arguments: CVarArg...) -> String {
        let format = resources.localizedString(forKey: key, value: key, table: nil)
        return arguments.isEmpty ? format : String(format: format, locale: Locale.current, arguments: arguments)
    }
}
