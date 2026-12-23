import Foundation

/// Supported UI languages for CartridgeBay.
public enum AppLanguage: String, Sendable, CaseIterable, Identifiable, Codable {
    case system
    case zhHans = "zh-Hans"
    case zhHant = "zh-Hant"
    case en
    case ja
    case ko

    public var id: String { rawValue }

    /// Native display name shown in the language picker (plus localized label for `.system`).
    public var displayName: String {
        switch self {
        case .system:
            return CartridgeBayL10n.tr("settings.language.system", "跟随系统")
        case .zhHans:
            return "简体中文"
        case .zhHant:
            return "繁體中文"
        case .en:
            return "English"
        case .ja:
            return "日本語"
        case .ko:
            return "한국어"
        }
    }

    /// Corresponding `.lproj` bundle directory name, or `nil` to follow macOS system language.
    public var lprojName: String? {
        self == .system ? nil : rawValue
    }

    /// Corresponding ES-DE `ApplicationLanguage` value written to `es_settings.xml`.
    public var esdeLanguageCode: String {
        switch self {
        case .zhHans:
            return "zh_CN"
        case .zhHant:
            return "zh_TW"
        case .en:
            return "en_US"
        case .ja:
            return "ja_JP"
        case .ko:
            return "ko_KR"
        case .system:
            return Self.esdeLanguageCode(forPreferredLanguages: Locale.preferredLanguages)
        }
    }

    /// Maps an ordered list of BCP-47 preferred language identifiers to an ES-DE `ApplicationLanguage` code.
    public static func esdeLanguageCode(forPreferredLanguages languages: [String]) -> String {
        for raw in languages {
            let tag = raw.lowercased().replacingOccurrences(of: "_", with: "-")
            if tag.hasPrefix("zh-hans") || tag.hasPrefix("zh-cn") || tag.hasPrefix("zh-sg") {
                return "zh_CN"
            }
            if tag.hasPrefix("zh-hant") || tag.hasPrefix("zh-tw") || tag.hasPrefix("zh-hk") || tag.hasPrefix("zh-mo") {
                return "zh_TW"
            }
            if tag.hasPrefix("ja") {
                return "ja_JP"
            }
            if tag.hasPrefix("ko") {
                return "ko_KR"
            }
            if tag.hasPrefix("en") {
                return "en_US"
            }
        }
        return "automatic"
    }
}

/// Thread-safe localization resolver backed by macOS `.lproj/Localizable.strings` bundles.
public final class CartridgeBayL10n: @unchecked Sendable {
    public static let shared = CartridgeBayL10n()

    private let lock = NSLock()
    private var currentLanguage: AppLanguage
    private var rootBundle: Bundle
    private var resolvedBundle: Bundle

    public init(language: AppLanguage = .system, rootBundle: Bundle = .main) {
        self.currentLanguage = language
        self.rootBundle = rootBundle
        self.resolvedBundle = Self.resolveBundle(for: language, in: rootBundle)
    }

    public var language: AppLanguage {
        get {
            lock.lock()
            defer { lock.unlock() }
            return currentLanguage
        }
        set {
            lock.lock()
            currentLanguage = newValue
            resolvedBundle = Self.resolveBundle(for: newValue, in: rootBundle)
            lock.unlock()
        }
    }

    public func configure(language: AppLanguage, rootBundle: Bundle = .main) {
        lock.lock()
        self.currentLanguage = language
        self.rootBundle = rootBundle
        self.resolvedBundle = Self.resolveBundle(for: language, in: rootBundle)
        lock.unlock()
    }

    public func string(_ key: String, fallback: String) -> String {
        lock.lock()
        let bundle = resolvedBundle
        lock.unlock()
        return bundle.localizedString(forKey: key, value: fallback, table: nil)
    }

    public static func tr(_ key: String, _ fallback: String) -> String {
        shared.string(key, fallback: fallback)
    }

    public static func fmt(_ key: String, _ fallback: String, _ args: CVarArg...) -> String {
        let template = shared.string(key, fallback: fallback)
        return String(format: template, arguments: args)
    }

    private static func resolveBundle(for language: AppLanguage, in rootBundle: Bundle) -> Bundle {
        guard let code = language.lprojName else {
            return rootBundle
        }
        if let path = rootBundle.path(forResource: code, ofType: "lproj"),
           let bundle = Bundle(path: path) {
            return bundle
        }
        return rootBundle
    }
}
