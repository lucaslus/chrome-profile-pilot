import Foundation
import ProfileCore

enum AppLanguage: String, CaseIterable {
    case system, chinese = "zh-Hans", english = "en"

    var title: String {
        switch self {
        case .system: return L10n.text("System default")
        case .chinese: return "简体中文"
        case .english: return "English"
        }
    }

    // Only inspect the app domain here. The global AppleLanguages also contains an ordered list.
    static var selected: Self {
        guard let id = Bundle.main.bundleIdentifier,
              let languages = UserDefaults.standard.persistentDomain(forName: id)?["AppleLanguages"] as? [String],
              let first = languages.first else { return .system }
        switch Locale(identifier: first).language.languageCode?.identifier {
        case "zh": return .chinese
        case "en": return .english
        default: return .system
        }
    }

    func save() {
        if self == .system {
            UserDefaults.standard.removeObject(forKey: "AppleLanguages")
        } else {
            UserDefaults.standard.set([rawValue], forKey: "AppleLanguages")
        }
        UserDefaults.standard.synchronize()
    }
}
