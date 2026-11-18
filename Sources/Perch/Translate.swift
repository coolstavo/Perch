import SwiftUI
import Translation

// The translator itself is TranslateBar's own source (Sources/Perch/TranslateBar), used unchanged,
// so engines, tone, furigana and romaji behave exactly as in the app. This file only hosts it.

extension Notification.Name {
    static let perchOpenTranslate = Notification.Name("perch.openTranslate")
}

@MainActor
enum TranslateHost {
    /// One model shared by the Nook widget and the Translate tab. Created on first use,
    /// because reading TranslateBar's API keys can raise a one-time Keychain prompt.
    static let model = TranslationModel()

    /// API keys and engine settings live in TranslateBar itself.
    static func openApp() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "dev.gustavo.TranslateBar") else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }
}

/// The full TranslateBar interface, as its own tab.
struct TranslateTab: View {
    @ObservedObject private var model = TranslateHost.model

    var body: some View {
        ScrollView(showsIndicators: false) {
            TranslatorView(model: model, openSettings: TranslateHost.openApp)
                .frame(maxWidth: .infinity)
        }
    }
}

/// Compact translator for the Nook row, driven by the same model as the tab.
struct TranslateWidget: View {
    @ObservedObject private var model = TranslateHost.model
    @ObservedObject private var settings = Settings.shared
    @State private var picking = false
    @State private var copied = false

    var body: some View {
        Card(title: nil) {
            HStack(spacing: 5) {
                Text("TRANSLATE").font(.system(size: 9, weight: .bold)).foregroundStyle(.white.opacity(0.4))
                Spacer(minLength: 0)
                if let name = model.detectedName, !name.isEmpty {
                    Text(name).font(.system(size: 9, weight: .medium)).foregroundStyle(.white.opacity(0.5)).lineLimit(1)
                    Image(systemName: "arrow.right").font(.system(size: 7, weight: .bold)).foregroundStyle(.white.opacity(0.4))
                }
                Button { withAnimation(settings.spring) { picking.toggle() } } label: {
                    HStack(spacing: 2) {
                        Text(model.targetLanguage.name).lineLimit(1)
                        Image(systemName: "chevron.down").font(.system(size: 6, weight: .bold))
                            .rotationEffect(.degrees(picking ? 180 : 0))
                    }
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(settings.accentColor)
                }
                .buttonStyle(Press())
            }
            if picking {
                ScrollView(showsIndicators: false) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 4)], spacing: 4) {
                        ForEach(Language.all) { language in
                            Button(language.name) {
                                model.targetCode = language.code
                                withAnimation(settings.spring) { picking = false }
                            }
                            .buttonStyle(Chip(active: language.code == model.targetCode))
                        }
                    }
                }
                .transition(.blurFade)
            } else {
                TextEditor(text: $model.sourceText)
                    .font(.system(size: 11))
                    .scrollContentBackground(.hidden)
                    .scrollIndicators(.never)
                    .frame(maxHeight: .infinity)
                    .overlay(alignment: .topLeading) {
                        if model.sourceText.isEmpty {
                            Text("Type or paste to translate").font(.system(size: 11)).foregroundStyle(.white.opacity(0.3))
                                .padding(.leading, 5).allowsHitTesting(false)
                        }
                    }
                Rectangle().fill(.white.opacity(0.1)).frame(height: 1)
                ScrollView(showsIndicators: false) {
                    result.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 5)
                }
                .frame(maxHeight: .infinity)
                HStack(spacing: 9) {
                    icon("doc.on.clipboard", help: "Paste and translate") { model.pasteFromClipboard() }
                    icon("xmark", help: "Clear") { model.clear() }
                    icon("speaker.wave.2.fill", help: "Listen") { model.speak(.result) }
                    Spacer(minLength: 0)
                    if model.isTranslating { ProgressView().controlSize(.mini) }
                    Text(model.engineCaption).font(.system(size: 8, weight: .medium)).foregroundStyle(.white.opacity(0.35)).lineLimit(1)
                    icon(copied ? "checkmark" : "doc.on.doc", help: "Copy translation") {
                        guard !model.translatedText.isEmpty else { return }
                        model.copyTranslation()
                        copied = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { copied = false }
                    }
                    icon("arrow.up.left.and.arrow.down.right", help: "Open the full translator") {
                        NotificationCenter.default.post(name: .perchOpenTranslate, object: nil)
                    }
                }
            }
        }
        .frame(minWidth: 200)
        .translationTask(model.appleConfig) { session in await model.performApple(session: session) }
        .onChange(of: model.sourceText) { model.sourceTextChanged() }
        .animation(settings.spring, value: model.translatedText)
    }

    @ViewBuilder private var result: some View {
        if let error = model.errorMessage {
            Text(error).font(.system(size: 9)).foregroundStyle(.orange).textSelection(.enabled)
        } else if model.needsAPIKey {
            Text("\(model.engine.label) needs an API key. Add it in TranslateBar, or switch engine in the full translator.")
                .font(.system(size: 9)).foregroundStyle(.orange)
        } else if model.translatedText.isEmpty {
            Text(model.isTranslating ? "Translating…" : " ").font(.system(size: 12)).foregroundStyle(.white.opacity(0.35))
        } else if let reading = model.resultReading, model.showFurigana || model.showRomaji {
            VStack(alignment: .leading, spacing: 3) {
                if model.showFurigana {
                    FuriganaText(reading: reading, size: 12)
                } else {
                    Text(model.translatedText).font(.system(size: 12, weight: .semibold)).textSelection(.enabled)
                }
                if model.showRomaji, !reading.romaji.isEmpty {
                    Text(reading.romaji).font(.system(size: 9)).foregroundStyle(.white.opacity(0.55)).textSelection(.enabled)
                }
            }
        } else {
            Text(model.translatedText).font(.system(size: 12, weight: .semibold)).textSelection(.enabled)
        }
    }

    private func icon(_ name: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name).font(.system(size: 10, weight: .bold)).foregroundStyle(.white.opacity(0.55))
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(Press())
        .help(help)
    }
}
