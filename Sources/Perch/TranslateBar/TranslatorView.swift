import SwiftUI
import Translation

struct TranslatorView: View {
    @ObservedObject var model: TranslationModel
    var openSettings: () -> Void

    @FocusState private var sourceFocused: Bool
    @Namespace private var glassSpace
    @State private var copied = false
    @State private var swapTurns = 0.0
    @State private var resultHeight: CGFloat = 44
    @State private var sourceReadingHeight: CGFloat = 40

    private let card = RoundedRectangle(cornerRadius: 18, style: .continuous)

    var body: some View {
        VStack(spacing: 12) {
            header
            if model.needsAPIKey {
                keyBanner.transition(.move(edge: .top).combined(with: .opacity))
            }
            sourceCard
            resultCard
            footer
        }
        .padding(14)
        .frame(width: 440)
        .translationTask(model.appleConfig) { session in
            await model.performApple(session: session)
        }
        .onChange(of: model.sourceText) { model.sourceTextChanged() }
        .onChange(of: model.focusToken) { focusSource() }
        .onAppear { focusSource() }
        .animation(.smooth(duration: 0.28), value: model.translatedText)
        .animation(.smooth(duration: 0.28), value: model.errorMessage)
        .animation(.smooth(duration: 0.28), value: model.needsAPIKey)
        .animation(.smooth(duration: 0.28), value: model.engine)
    }

    private func focusSource() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { sourceFocused = true }
    }

    // MARK: - Header: language pills that merge into one glass shape

    private var header: some View {
        HStack(spacing: 10) {
            GlassEffectContainer(spacing: 14) {
                HStack(spacing: 6) {
                    languageMenu(selection: $model.sourceCode, includeDetect: true, title: sourceTitle)
                        .glassEffectID("source", in: glassSpace)

                    Button {
                        withAnimation(.bouncy(duration: 0.45)) { swapTurns += 180 }
                        model.swapLanguages()
                    } label: {
                        Image(systemName: "arrow.left.arrow.right")
                            .font(.system(size: 12, weight: .semibold))
                            .rotationEffect(.degrees(swapTurns))
                            .frame(width: 32, height: 32)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: .circle)
                    .glassEffectID("swap", in: glassSpace)
                    .help("Swap languages")

                    languageMenu(selection: $model.targetCode, includeDetect: false, title: model.targetLanguage.name)
                        .glassEffectID("target", in: glassSpace)
                }
            }

            Button(action: openSettings) {
                Image(systemName: "gearshape")
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 32, height: 32)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .help("Settings  ⌘,")
            .keyboardShortcut(",", modifiers: .command)
        }
    }

    private var sourceTitle: String {
        guard model.sourceCode == "auto" else { return model.sourceLanguage.name }
        if let name = model.detectedName, !name.isEmpty, !model.translatedText.isEmpty { return name }
        return "Detect"
    }

    private func languageMenu(selection: Binding<String>, includeDetect: Bool, title: String) -> some View {
        Menu {
            Picker("Language", selection: selection) {
                if includeDetect {
                    Label("Detect language", systemImage: "wand.and.sparkles").tag("auto")
                    Divider()
                }
                ForEach(Language.all) { Text($0.name).tag($0.code) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            HStack(spacing: 5) {
                if includeDetect && selection.wrappedValue == "auto" {
                    Image(systemName: "wand.and.sparkles")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.tint)
                }
                Text(title)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.secondary)
            }
            .font(.system(size: 13, weight: .medium))
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 32)
            .contentShape(Capsule())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .glassEffect(.regular.interactive(), in: .capsule)
    }

    // MARK: - API key banner

    private var keyBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "key.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.orange)
                .frame(width: 28, height: 28)
                .background(Circle().fill(.orange.opacity(0.15)))
            VStack(alignment: .leading, spacing: 1) {
                Text("\(model.engine.label) needs an API key")
                    .font(.system(size: 12, weight: .semibold))
                Text("Add it in Settings, or switch to Apple for free.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Button("Add key", action: openSettings)
                .buttonStyle(.glass)
                .controlSize(.small)
        }
        .padding(10)
        .background(card.fill(.orange.opacity(0.08)))
        .overlay(card.strokeBorder(.orange.opacity(0.2)))
    }

    // MARK: - Source

    private var sourceCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Native field: AppKit owns the placeholder, so it also hides while IME text is being composed.
            TextField("Text to translate", text: $model.sourceText,
                      prompt: Text("Type or paste text to translate"), axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 15))
                .lineLimit(5, reservesSpace: true)
                .focused($sourceFocused)
                .onSubmit { model.translateNow() }
                .padding(.horizontal, 14)
                .padding(.top, 12)
                .frame(height: 104, alignment: .topLeading)

            if let reading = model.sourceReading, model.showFurigana || model.showRomaji {
                sourceReadingPanel(reading).transition(.opacity)
            }

            HStack(spacing: 0) {
                toolButton("speaker.wave.2.fill", active: model.speaking == .source, help: "Listen") { model.speak(.source) }
                    .disabled(model.sourceText.isEmpty)
                toolButton("doc.on.clipboard", help: "Paste from clipboard") { model.pasteFromClipboard() }
                if !model.sourceText.isEmpty {
                    toolButton("xmark.circle.fill", help: "Clear") { model.clear() }
                        .transition(.opacity)
                }
                if model.sourceReading != nil { readingToggles }
                Spacer()
                Text("\(model.sourceText.count)")
                    .font(.system(size: 10, weight: .medium).monospacedDigit())
                    .foregroundStyle(.tertiary)
                    .contentTransition(.numericText())
                    .padding(.trailing, 6)
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 6)
        }
        .background(card.fill(.background.opacity(0.6)))
        .overlay(card.strokeBorder(.primary.opacity(0.08)))
    }

    // MARK: - Result

    private var resultCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(model.targetLanguage.name.uppercased())
                    .font(.system(size: 10, weight: .bold))
                    .tracking(0.8)
                    .foregroundStyle(.tint)
                if model.sourceCode == "auto", let name = model.detectedName, !name.isEmpty, !model.translatedText.isEmpty {
                    Text("from \(name)")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if model.isTranslating {
                    ProgressView().controlSize(.mini)
                }
            }

            ScrollView {
                resultText
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { resultHeight = $0 }
            }
            .scrollIndicators(.automatic)
            .frame(height: min(max(resultHeight, 44), 220))

            HStack(spacing: 0) {
                toolButton("speaker.wave.2.fill", active: model.speaking == .result, help: "Listen") { model.speak(.result) }
                    .disabled(model.translatedText.isEmpty)
                toolButton(copied ? "checkmark" : "doc.on.doc", help: "Copy  ⇧⌘C") {
                    model.copyTranslation()
                    withAnimation(.snappy) { copied = true }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { withAnimation(.snappy) { copied = false } }
                }
                .keyboardShortcut("c", modifiers: [.command, .shift])
                .disabled(model.translatedText.isEmpty)
                if model.resultReading != nil { readingToggles }
                Spacer()
                Text(model.engineCaption)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.tertiary)
                    .padding(.trailing, 2)
            }
            .padding(.leading, -6)
        }
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .padding(.bottom, 6)
        .background(
            card.fill(LinearGradient(colors: [Color.accentColor.opacity(0.16), Color.accentColor.opacity(0.04)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
        )
        .overlay(card.strokeBorder(Color.accentColor.opacity(0.22)))
    }

    @ViewBuilder private var resultText: some View {
        if let error = model.errorMessage {
            Label {
                Text(error).textSelection(.enabled)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            }
            .font(.system(size: 13))
            .foregroundStyle(.secondary)
        } else if model.translatedText.isEmpty {
            HStack(spacing: 4) {
                Text(model.isTranslating ? "Translating" : "Translation appears here")
                if model.isTranslating {
                    Image(systemName: "ellipsis").symbolEffect(.variableColor.iterative.dimInactiveLayers)
                }
            }
            .font(.system(size: 15))
            .foregroundStyle(.tertiary)
        } else if let reading = model.resultReading, model.showFurigana || model.showRomaji {
            readingContent(reading, plainText: model.translatedText, size: 15)
                .opacity(model.isTranslating ? 0.45 : 1)
                .id(model.translatedText)
                .transition(.opacity.combined(with: .offset(y: 4)))
        } else {
            Text(model.translatedText)
                .font(.system(size: 15, weight: .medium))
                .textSelection(.enabled)
                .opacity(model.isTranslating ? 0.45 : 1)
                .id(model.translatedText)
                .transition(.opacity.combined(with: .offset(y: 4)))
        }
    }

    // MARK: - Japanese readings

    private func sourceReadingPanel(_ reading: JapaneseReading) -> some View {
        VStack(spacing: 0) {
            Rectangle().fill(.primary.opacity(0.08)).frame(height: 1).padding(.horizontal, 14)
            ScrollView {
                readingContent(reading, plainText: model.sourceText, size: 14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { sourceReadingHeight = $0 }
            }
            .frame(height: min(max(sourceReadingHeight, 30), 120))
        }
    }

    @ViewBuilder
    private func readingContent(_ reading: JapaneseReading, plainText: String, size: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if model.showFurigana {
                FuriganaText(reading: reading, size: size)
            } else {
                Text(plainText).font(.system(size: size, weight: .medium)).textSelection(.enabled)
            }
            if model.showRomaji, !reading.romaji.isEmpty {
                Text(reading.romaji)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }
    }

    private var readingToggles: some View {
        HStack(spacing: 0) {
            readingToggle("ふ", isOn: $model.showFurigana, help: "Show furigana")
            readingToggle("Rō", isOn: $model.showRomaji, help: "Show romaji")
        }
        .transition(.opacity)
    }

    private func readingToggle(_ label: String, isOn: Binding<Bool>, help: String) -> some View {
        Button {
            withAnimation(.smooth(duration: 0.2)) { isOn.wrappedValue.toggle() }
        } label: {
            Text(label)
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .frame(width: 28, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .foregroundStyle(isOn.wrappedValue ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
        .help(help)
        .accessibilityLabel(help)
    }

    // MARK: - Footer

    private var footer: some View {
        HStack(spacing: 8) {
            engineMenu
            if model.engine.supportsTone {
                Picker("Tone", selection: $model.tone) {
                    ForEach(Tone.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.small)
                .frame(width: 168)
                .help("Tone of the translation")
                .transition(.opacity.combined(with: .scale(scale: 0.92)))
            }
            Spacer(minLength: 0)
            Button {
                model.translateNow()
            } label: {
                HStack(spacing: 5) {
                    Text("Translate")
                    Image(systemName: "return").font(.system(size: 10, weight: .bold)).opacity(0.7)
                }
                .font(.system(size: 12, weight: .semibold))
            }
            .buttonStyle(.glassProminent)
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(model.sourceText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .help("Translate  ⌘↩")
        }
    }

    private var engineMenu: some View {
        Menu {
            Picker("Engine", selection: $model.engine) {
                ForEach(Engine.allCases) { engine in
                    Label(engine.label + (model.hasKey(engine) ? "" : "  (needs key)"), systemImage: engine.symbol).tag(engine)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
            Divider()
            Button("Settings…", action: openSettings)
        } label: {
            HStack(spacing: 5) {
                Image(systemName: model.engine.symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.tint)
                Text(model.engine.label)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.secondary)
            }
            .font(.system(size: 12, weight: .medium))
            .padding(.horizontal, 12)
            .frame(height: 28)
            .contentShape(Capsule())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .glassEffect(.regular.interactive(), in: .capsule)
        .help("Translation engine")
    }

    private func toolButton(_ symbol: String, active: Bool = false, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .symbolEffect(.variableColor.iterative, isActive: active)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 28, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .foregroundStyle(active ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
        .help(help)
    }
}
