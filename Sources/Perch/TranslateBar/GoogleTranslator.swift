import Foundation

/// Google Cloud Translation API, Basic edition (v2), authenticated with an API key.
enum GoogleTranslator {
    private static let endpoint = URL(string: "https://translation.googleapis.com/language/translate/v2")!

    static func translate(text: String, from: Language, to: Language, apiKey: String) async throws -> TranslationResult {
        guard !apiKey.isEmpty else { throw TranslateError.noAPIKey(.google) }

        var body: [String: Any] = ["q": text, "target": to.googleCode, "format": "text"]
        if from.code != "auto" { body["source"] = from.googleCode }

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        // Header instead of ?key= so the key never ends up in a URL.
        request.setValue(apiKey, forHTTPHeaderField: "X-goog-api-key")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw TranslateError.badResponse }
        guard http.statusCode == 200 else { throw TranslateError.from(status: http.statusCode, data: data) }

        guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let translations = (json["data"] as? [String: Any])?["translations"] as? [[String: Any]],
              let first = translations.first,
              let translated = first["translatedText"] as? String
        else { throw TranslateError.badResponse }

        let detected = Language.normalize(first["detectedSourceLanguage"] as? String ?? from.code)
        return TranslationResult(translation: translated,
                                 detectedName: Language.displayName(detected),
                                 detectedCode: detected)
    }
}
