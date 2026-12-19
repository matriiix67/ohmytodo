import Foundation

/// A device preference. User-created titles and group names never pass through this lookup.
enum AppLanguage: String, CaseIterable, Sendable {
    case system
    case simplifiedChinese = "zh-Hans"
    case english = "en"

    static let defaultsKey = "OhMyTodo.settings.language"

    static func saved(in defaults: UserDefaults = .standard) -> Self {
        defaults.string(forKey: defaultsKey).flatMap(Self.init(rawValue:)) ?? .system
    }

    func resolved(preferredLanguages: [String]? = nil) -> Self {
        guard self == .system else { return self }
        for identifier in preferredLanguages ?? Locale.preferredLanguages {
            switch Locale(identifier: identifier).language.languageCode?.identifier {
            case "zh": return .simplifiedChinese
            case "en": return .english
            default: continue
            }
        }
        return .english
    }

    var locale: Locale { Locale(identifier: resolved().rawValue) }

    private static let englishBundle = Bundle.main.url(forResource: "en", withExtension: "lproj")
        .flatMap(Bundle.init(url:))

    /// For menus, notification content and preformatted strings outside SwiftUI's locale environment.
    func text(_ key: String, _ args: CVarArg...) -> String {
        let format = resolved() == .english
            ? Self.englishBundle?.localizedString(forKey: key, value: key, table: nil) ?? key
            : key
        return args.isEmpty ? format : String(format: format, arguments: args)
    }
}
