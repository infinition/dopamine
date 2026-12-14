import Foundation
import Observation

enum AppLanguage: String, Codable, CaseIterable, Identifiable {
    case system
    case english
    case french

    var id: String { rawValue }
}

@Observable
final class L10n {
    static let shared = L10n()

    private(set) var language: AppLanguage = .system
    private(set) var strings: [String: String] = [:]
    private(set) var locale: Locale = Locale(identifier: "en")

    private init() {
        load(for: .system)
    }

    func setLanguage(_ language: AppLanguage) {
        self.language = language
        load(for: language)
    }

    func t(_ key: String, _ args: CVarArg...) -> String {
        render(key, args)
    }

    func t(_ key: String, arguments: [CVarArg]) -> String {
        render(key, arguments)
    }

    func plural(_ key: String, count: Int) -> String {
        let languageCode = locale.language.languageCode?.identifier ?? "en"
        let isSingular: Bool
        if languageCode == "fr" {
            isSingular = abs(count) <= 1
        } else {
            isSingular = abs(count) == 1
        }
        let suffix = isSingular ? "one" : "other"
        let template = strings["\(key).\(suffix)"] ?? strings["\(key).other"] ?? strings[key] ?? key
        return String(format: template, locale: locale, arguments: [count])
    }

    func formatDate(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(locale))
    }

    func formatDecimal(_ value: Double, fractionDigits: Int = 1) -> String {
        String(format: "%.\(fractionDigits)f", locale: locale, value)
    }

    private func render(_ key: String, _ args: [CVarArg]) -> String {
        let template = strings[key] ?? key
        guard !args.isEmpty else { return template }
        return String(format: template, locale: locale, arguments: args)
    }

    private func load(for language: AppLanguage) {
        let code: String
        switch language {
        case .english:
            code = "en"
        case .french:
            code = "fr"
        case .system:
            let preferred = Locale.preferredLanguages.first ?? "en"
            code = preferred.lowercased().hasPrefix("fr") ? "fr" : "en"
        }
        locale = Locale(identifier: code)
        if let url = Self.localeFileURL(code: code),
           let data = try? Data(contentsOf: url),
           let dictionary = try? JSONDecoder().decode([String: String].self, from: data) {
            strings = dictionary
        } else {
            strings = [:]
        }
    }

    static func localeFileURL(code: String) -> URL? {
        let fileManager = FileManager.default
        var candidates: [URL] = []

        if let env = ProcessInfo.processInfo.environment["DOPAMINE_LOCALES_DIR"], !env.isEmpty {
            candidates.append(URL(fileURLWithPath: env, isDirectory: true))
        }
        if let resourceURL = Bundle.main.resourceURL {
            candidates.append(resourceURL.appendingPathComponent("locales", isDirectory: true))
        }
        candidates.append(URL(fileURLWithPath: fileManager.currentDirectoryPath, isDirectory: true).appendingPathComponent("locales", isDirectory: true))

        let sourceRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        candidates.append(sourceRoot.appendingPathComponent("locales", isDirectory: true))

        for directory in candidates {
            let url = directory.appendingPathComponent("\(code).json")
            if fileManager.fileExists(atPath: url.path) {
                return url
            }
        }
        return nil
    }
}

func tr(_ key: String, _ args: CVarArg...) -> String {
    L10n.shared.t(key, arguments: args)
}

func trPlural(_ key: String, count: Int) -> String {
    L10n.shared.plural(key, count: count)
}

func trDate(_ date: Date) -> String {
    L10n.shared.formatDate(date)
}

func trDecimal(_ value: Double, fractionDigits: Int = 1) -> String {
    L10n.shared.formatDecimal(value, fractionDigits: fractionDigits)
}
