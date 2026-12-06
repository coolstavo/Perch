import AppKit
import AVFoundation
import NaturalLanguage
import SwiftUI
import Translation

enum SpeakTarget { case source, result }

@MainActor
final class TranslationModel: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    private let defaults = UserDefaults.standard

    @Published var sourceText = "" { didSet { updateSourceReading() } }
    @Published var translatedText = "" { didSet { updateResultReading() } }
    @Published var detectedName: String?
    @Published var detectedCode: String? { didSet { updateSourceReading() } }
    @Published private(set) var sourceReading: JapaneseReading?
    @Published private(set) var resultReading: JapaneseReading?
    @Published var isTranslating = false
    @Published var errorMessage: String?
    @Published var focusToken = 0
    @Published var speaking: SpeakTarget?

    @Published var sourceCode: String { didSet { defaults.set(sourceCode, forKey: "sourceCode"); updateSourceReading(); retranslateIfNeeded() } }
    @Published var targetCode: String { didSet { defaults.set(targetCode, forKey: "targetCode"); updateResultReading(); retranslateIfNeeded() } }
    @Published var tone: Tone { didSet { defaults.set(tone.rawValue, forKey: "tone"); retranslateIfNeeded() } }
    @Published var engine: Engine { didSet { defaults.set(engine.rawValue, forKey: "engine"); errorMessage = nil; retranslateIfNeeded() } }
    @Published var model: ClaudeModel { didSet { defaults.set(model.rawValue, forKey: "model") } }
    @Published var autoTranslate: Bool { didSet { defaults.set(autoTranslate, forKey: "autoTranslate") } }
    @Published var pasteClipboardOnOpen: Bool { didSet { defaults.set(pasteClipboardOnOpen, forKey: "pasteClipboardOnOpen") } }
    @Published var showFurigana: Bool { didSet { defaults.set(showFurigana, forKey: "showFurigana") } }
    @Published var showRomaji: Bool { didSet { defaults.set(showRomaji, forKey: "showRomaji") } }
    @Published private(set) var anthropicKey: String
    @Published private(set) var googleKey: String

    // Apple on-device bridge: SwiftUI's .translationTask fires when this changes.
    @Published var appleConfig: TranslationSession.Configuration?
    private var pendingAppleText: String?

    private var task: Task<Void, Never>?
    private var debounceTask: Task<Void, Never>?
    private var requestID = 0
    private var lastCompletedKey: String?
    private let synthesizer = AVSpeechSynthesizer()
    private var currentUtterance: ObjectIdentifier?

    override init() {
        sourceCode = defaults.string(forKey: "sourceCode") ?? "auto"
        targetCode = defaults.string(forKey: "targetCode") ?? "en"
        tone = Tone(rawValue: defaults.string(forKey: "tone") ?? "") ?? .natural
        model = ClaudeModel(rawValue: defaults.string(forKey: "model") ?? "") ?? .opus
        autoTranslate = defaults.object(forKey: "autoTranslate") as? Bool ?? true
        pasteClipboardOnOpen = defaults.object(forKey: "pasteClipboardOnOpen") as? Bool ?? true
        showFurigana = defaults.object(forKey: "showFurigana") as? Bool ?? true
        showRomaji = defaults.object(forKey: "showRomaji") as? Bool ?? true
        let anthropic = Keychain.read(.anthropic)
        let google = Keychain.read(.google)
        anthropicKey = anthropic
        googleKey = google
        engine = Engine(rawValue: defaults.string(forKey: "engine") ?? "")
            ?? (!anthropic.isEmpty ? .claude : !google.isEmpty ? .google : .apple)
        super.init()
        synthesizer.delegate = self
    }

    var sourceLanguage: Language { Language.named(sourceCode) }
    var targetLanguage: Language { Language.named(targetCode) }

    func hasKey(_ engine: Engine) -> Bool {
        switch engine {
        case .claude: return !anthropicKey.isEmpty
        case .google: return !googleKey.isEmpty
        case .apple: return true
        }
    }

    var needsAPIKey: Bool { !hasKey(engine) }

    var engineCaption: String {
        switch engine {
        case .claude: return "Claude \(model.shortName)"
        case .google: return "Google Translate"
        case .apple: return "Apple · on-device"
        }
    }

    func saveKey(_ value: String, for engine: Engine) {
        guard let slot = engine.keychainKey else { return }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        Keychain.save(trimmed, for: slot)
        switch slot {
        case .anthropic: anthropicKey = trimmed
        case .google: googleKey = trimmed
        }
        if !trimmed.isEmpty, engine == self.engine { errorMessage = nil; retranslateIfNeeded() }
    }

    // MARK: - Triggers

    func sourceTextChanged() {
        debounceTask?.cancel()
        if sourceText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            task?.cancel()
            translatedText = ""
            detectedName = nil
            detectedCode = nil
            errorMessage = nil
            isTranslating = false
            return
        }
        guard autoTranslate else { return }
        debounceTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(800))
            guard !Task.isCancelled else { return }
            self?.translateNow()
        }
    }

    private func retranslateIfNeeded() {
        guard !sourceText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        translateNow()
    }

    func swapLanguages() {
        let detected = detectedCode.flatMap { $0.isEmpty ? nil : $0 }
        let newTarget = sourceCode == "auto" ? (detected ?? "en") : sourceCode
        let newSource = targetCode
        let newText = translatedText
        debounceTask?.cancel()
        task?.cancel()
        let savedAuto = autoTranslate
        autoTranslate = false
        sourceText = newText
        translatedText = ""
        sourceCode = Language.all.contains { $0.code == newSource } ? newSource : "auto"
        targetCode = newTarget
        autoTranslate = savedAuto
        if !newText.isEmpty { translateNow() }
    }

    func pasteFromClipboard() {
        guard let text = NSPasteboard.general.string(forType: .string), !text.isEmpty else { return }
        sourceText = text
        translateNow()
    }

    func clear() {
        sourceText = ""
        focusToken += 1
    }

    /// Shows a ready-made translation without asking any engine (used by the demo for screenshots).
    func showCanned(source: String, result: String) {
        debounceTask?.cancel()
        task?.cancel()
        sourceText = source
        translatedText = result
        errorMessage = nil
        isTranslating = false
        lastCompletedKey = completionKey(for: source.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    func translateNow() {
        debounceTask?.cancel()
        let text = sourceText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let key = completionKey(for: text)
        if key == lastCompletedKey, !translatedText.isEmpty, errorMessage == nil { return }

        task?.cancel()
        errorMessage = nil
        requestID += 1
        let id = requestID
        isTranslating = true
        let from = sourceLanguage, to = targetLanguage

        switch engine {
        case .claude:
            let tone = tone, model = model, apiKey = anthropicKey
            runRemote(id: id, key: key) {
                try await ClaudeTranslator.translate(text: text, from: from, to: to, tone: tone, model: model, apiKey: apiKey)
            }
        case .google:
            let apiKey = googleKey
            runRemote(id: id, key: key) {
                try await GoogleTranslator.translate(text: text, from: from, to: to, apiKey: apiKey)
            }
        case .apple:
            // Apple's own detection is unreliable on longer text, so detect first with NaturalLanguage.
            var sourceID = sourceCode == "auto" ? nil : sourceCode
            if sourceID == nil, let detected = Self.detectLanguage(text) {
                sourceID = detected
                detectedCode = detected
                detectedName = Language.displayName(detected)
            }
            if let sourceID, Self.sameLanguage(sourceID, targetCode) {
                translatedText = text
                lastCompletedKey = key
                isTranslating = false
                return
            }
            pendingAppleText = text
            let source = sourceID.map { Locale.Language(identifier: $0) }
            let target = Locale.Language(identifier: targetCode)
            if appleConfig?.source == source, appleConfig?.target == target {
                // An identical configuration does not re-fire .translationTask; invalidate() is what re-runs it.
                appleConfig?.invalidate()
            } else {
                appleConfig = TranslationSession.Configuration(source: source, target: target)
            }
        }
    }

    static func detectLanguage(_ text: String) -> String? {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        guard let language = recognizer.dominantLanguage, language != .undetermined else { return nil }
        return Language.normalize(language.rawValue)
    }

    private static func sameLanguage(_ a: String, _ b: String) -> Bool {
        if a == b { return true }
        // "pt-BR" vs "pt-PT" and "zh-Hans" vs "zh-Hant" are different targets; plain bases are equal otherwise.
        let baseA = a.split(separator: "-").first, baseB = b.split(separator: "-").first
        return baseA == baseB && !(a.contains("-") && b.contains("-"))
    }

    private func completionKey(for text: String) -> String {
        "\(engine.rawValue)|\(model.rawValue)|\(sourceCode)|\(targetCode)|\(tone.rawValue)|\(text)"
    }

    private func runRemote(id: Int, key: String, _ operation: @escaping () async throws -> TranslationResult) {
        task = Task { [weak self] in
            do {
                let result = try await operation()
                guard let self, !Task.isCancelled, id == self.requestID else { return }
                self.translatedText = result.translation
                self.detectedName = result.detectedName
                self.detectedCode = result.detectedCode
                self.lastCompletedKey = key
                self.isTranslating = false
            } catch is CancellationError {
            } catch let error as URLError where error.code == .cancelled {
            } catch {
                guard let self, id == self.requestID else { return }
                self.errorMessage = error.localizedDescription
                self.isTranslating = false
            }
        }
    }

    /// Called by the view's `.translationTask` with a session for `appleConfig`.
    func performApple(session: TranslationSession) async {
        guard let text = pendingAppleText else { return }
        pendingAppleText = nil
        let id = requestID
        do {
            let response = try await session.translate(text)
            guard id == requestID else { return }
            translatedText = response.targetText
            let code = Language.normalize(response.sourceLanguage.minimalIdentifier)
            detectedCode = code
            detectedName = Language.displayName(code)
            lastCompletedKey = completionKey(for: text)
            isTranslating = false
        } catch {
            guard id == requestID else { return }
            errorMessage = error.localizedDescription
            isTranslating = false
        }
    }

    func copyTranslation() {
        guard !translatedText.isEmpty else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(translatedText, forType: .string)
    }

    // MARK: - Japanese readings

    private func updateSourceReading() {
        let text = sourceText
        guard sourceIsJapanese(text) else { sourceReading = nil; return }
        sourceReading = Japanese.analyze(text)
    }

    private func updateResultReading() {
        resultReading = targetCode == "ja" ? Japanese.analyze(translatedText) : nil
    }

    private func sourceIsJapanese(_ text: String) -> Bool {
        if sourceCode == "ja" { return true }
        guard sourceCode == "auto", !text.isEmpty else { return false }
        return Japanese.containsKana(text) || detectedCode == "ja" || Self.detectLanguage(text) == "ja"
    }

    // MARK: - Speech

    func speak(_ target: SpeakTarget) {
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
            let wasSame = speaking == target
            speaking = nil
            currentUtterance = nil
            if wasSame { return }
        }
        let text = target == .source ? sourceText : translatedText
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let code = target == .source ? (sourceCode == "auto" ? (detectedCode ?? "") : sourceCode) : targetCode
        let utterance = AVSpeechUtterance(string: text)
        if !code.isEmpty { utterance.voice = AVSpeechSynthesisVoice(language: Language.named(code).speechCode) }
        currentUtterance = ObjectIdentifier(utterance)
        speaking = target
        synthesizer.speak(utterance)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in self.speechEnded(id) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in self.speechEnded(id) }
    }

    private func speechEnded(_ id: ObjectIdentifier) {
        guard currentUtterance == id else { return }
        currentUtterance = nil
        speaking = nil
    }
}
