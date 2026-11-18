import Foundation

struct Language: Identifiable, Hashable {
    let code: String      // BCP-47, "auto" for detection
    let name: String
    var id: String { code }

    static let auto = Language(code: "auto", name: "Detect language")

    static let all: [Language] = [
        Language(code: "en", name: "English"),
        Language(code: "nl", name: "Dutch"),
        Language(code: "pt-BR", name: "Portuguese (Brazil)"),
        Language(code: "pt-PT", name: "Portuguese (Portugal)"),
        Language(code: "es", name: "Spanish"),
        Language(code: "fr", name: "French"),
        Language(code: "de", name: "German"),
        Language(code: "it", name: "Italian"),
        Language(code: "ja", name: "Japanese"),
        Language(code: "zh-Hans", name: "Chinese (Simplified)"),
        Language(code: "zh-Hant", name: "Chinese (Traditional)"),
        Language(code: "ko", name: "Korean"),
        Language(code: "ru", name: "Russian"),
        Language(code: "uk", name: "Ukrainian"),
        Language(code: "pl", name: "Polish"),
        Language(code: "sv", name: "Swedish"),
        Language(code: "da", name: "Danish"),
        Language(code: "nb", name: "Norwegian"),
        Language(code: "fi", name: "Finnish"),
        Language(code: "tr", name: "Turkish"),
        Language(code: "ar", name: "Arabic"),
        Language(code: "hi", name: "Hindi"),
        Language(code: "id", name: "Indonesian"),
        Language(code: "vi", name: "Vietnamese"),
        Language(code: "th", name: "Thai"),
        Language(code: "el", name: "Greek"),
        Language(code: "he", name: "Hebrew"),
        Language(code: "cs", name: "Czech"),
        Language(code: "hu", name: "Hungarian"),
        Language(code: "ro", name: "Romanian"),
    ]

    static func named(_ code: String) -> Language {
        if code == "auto" { return .auto }
        return all.first { $0.code == code } ?? Language(code: code, name: displayName(code))
    }

    static func displayName(_ code: String) -> String {
        if let known = all.first(where: { $0.code == code }) { return known.name }
        return Locale(identifier: "en").localizedString(forIdentifier: code) ?? code
    }

    /// Maps a code reported by an engine ("zh-CN", "iw", "pt", "ja-JP") onto one from `all` where possible.
    static func normalize(_ raw: String) -> String {
        let lower = raw.lowercased()
        let aliases = ["zh": "zh-Hans", "zh-cn": "zh-Hans", "zh-sg": "zh-Hans", "zh-tw": "zh-Hant", "zh-hk": "zh-Hant",
                       "pt": "pt-BR", "iw": "he", "no": "nb", "nn": "nb"]
        if let alias = aliases[lower] { return alias }
        if let exact = all.first(where: { $0.code.lowercased() == lower }) { return exact.code }
        let base = String(lower.split(separator: "-").first ?? Substring(lower))
        if let alias = aliases[base] { return alias }
        if let match = all.first(where: { $0.code.lowercased() == base }) { return match.code }
        return raw
    }

    /// Google Cloud Translation uses a few legacy codes.
    var googleCode: String {
        switch code {
        case "zh-Hans": return "zh-CN"
        case "zh-Hant": return "zh-TW"
        case "pt-BR": return "pt"
        case "nb": return "no"
        default: return code
        }
    }

    /// Voice identifier for AVSpeechSynthesizer.
    var speechCode: String {
        switch code {
        case "zh-Hans": return "zh-CN"
        case "zh-Hant": return "zh-TW"
        case "nb": return "nb-NO"
        default: return code
        }
    }
}

enum Tone: String, CaseIterable, Identifiable {
    case natural, formal, casual
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
}

enum Engine: String, CaseIterable, Identifiable {
    case claude, google, apple
    var id: String { rawValue }

    var label: String {
        switch self {
        case .claude: return "Claude"
        case .google: return "Google"
        case .apple: return "Apple"
        }
    }

    var detail: String {
        switch self {
        case .claude: return "AI, tone and context aware"
        case .google: return "Google Cloud Translation"
        case .apple: return "On-device, offline, free"
        }
    }

    var symbol: String {
        switch self {
        case .claude: return "sparkles"
        case .google: return "globe"
        case .apple: return "apple.logo"
        }
    }

    var keyName: String {
        switch self {
        case .claude: return "Anthropic API key"
        case .google: return "Google Cloud API key"
        case .apple: return ""
        }
    }

    var keychainKey: KeychainKey? {
        switch self {
        case .claude: return .anthropic
        case .google: return .google
        case .apple: return nil
        }
    }

    var supportsTone: Bool { self == .claude }
}

enum ClaudeModel: String, CaseIterable, Identifiable {
    case opus = "claude-opus-5-5"
    case sonnet = "claude-sonnet-5-5"
    case haiku = "claude-haiku-5-5"
    var id: String { rawValue }
    var label: String {
        switch self {
        case .opus: return "Opus 5.5 · best quality"
        case .sonnet: return "Sonnet 5.5 · fast"
        case .haiku: return "Haiku 5.5 · fastest, cheapest"
        }
    }
    var shortName: String {
        switch self {
        case .opus: return "Opus 5.5"
        case .sonnet: return "Sonnet 5.5"
        case .haiku: return "Haiku 5.5"
        }
    }
}
