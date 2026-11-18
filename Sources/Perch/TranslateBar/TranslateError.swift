import Foundation

struct TranslationResult {
    let translation: String
    let detectedName: String
    let detectedCode: String
}

enum TranslateError: LocalizedError {
    case noAPIKey(Engine)
    case http(Int, String)
    case refusal
    case badResponse

    var errorDescription: String? {
        switch self {
        case .noAPIKey(let engine): return "Add your \(engine.keyName) in Settings."
        case .http(401, _): return "The API key was rejected. Check it in Settings."
        case .http(429, _): return "Rate limited. Try again in a moment."
        case .http(let code, let message): return message.isEmpty ? "Error \(code)." : message
        case .refusal: return "The model declined to translate this text."
        case .badResponse: return "Unexpected response from the translation service."
        }
    }
}

extension TranslateError {
    /// Pulls `error.message` out of a JSON error body (same shape for Anthropic and Google).
    static func from(status: Int, data: Data) -> TranslateError {
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let message = (json?["error"] as? [String: Any])?["message"] as? String ?? ""
        return .http(status, message)
    }
}
