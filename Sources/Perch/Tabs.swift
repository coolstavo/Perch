import ServiceManagement
import SwiftUI

// MARK: - Tray

struct TrayView: View {
    @ObservedObject private var tray = TrayStore.shared

    var body: some View {
        VStack(spacing: 8) {
            if tray.files.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "tray.and.arrow.down").font(.system(size: 26))
                    Text("Drop files on the notch to stash them here").font(.system(size: 11))
                }
                .foregroundStyle(.white.opacity(0.5))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(.white.opacity(0.15), style: StrokeStyle(lineWidth: 1, dash: [5])))
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(tray.files, id: \.self) { url in
                            TrayItem(url: url)
                        }
                    }
                }
                .frame(maxHeight: .infinity)
            }
            HStack(spacing: 6) {
                Button("Paste files") { tray.pasteFromClipboard() }.buttonStyle(Chip(active: false))
                Spacer()
                if !tray.files.isEmpty {
                    Button("AirDrop all") { tray.airDrop(tray.files) }.buttonStyle(Chip(active: true))
                    Button("Clear") { tray.files = [] }.buttonStyle(Chip(active: false))
                }
            }
        }
    }
}

struct TrayItem: View {
    let url: URL
    @State private var hover = false

    var body: some View {
        VStack(spacing: 4) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                .resizable().frame(width: 52, height: 52)
            Text(url.lastPathComponent)
                .font(.system(size: 10))
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .frame(width: 84)
        }
        .padding(8)
        .frame(maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(hover ? 0.14 : 0.07)))
        .onHover { hover = $0 }
        .onDrag { NSItemProvider(object: url as NSURL) }
        .onTapGesture(count: 2) { NSWorkspace.shared.open(url) }
        .contextMenu {
            Button("Open") { NSWorkspace.shared.open(url) }
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            Button("AirDrop") { TrayStore.shared.airDrop([url]) }
            let targets = Converter.targets(for: url)
            if !targets.isEmpty {
                Menu("Convert to") {
                    ForEach(targets, id: \.self) { ext in
                        Button(ext.uppercased()) { Converter.convert(url, to: ext) }
                    }
                }
            }
            Button("Copy") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.writeObjects([url as NSURL])
            }
            Divider()
            Button("Remove from tray") { TrayStore.shared.files.removeAll { $0 == url } }
        }
    }
}

// MARK: - Clipboard

struct ClipboardView: View {
    @ObservedObject private var clipboard = ClipboardService.shared
    @State private var copied: String?

    var body: some View {
        if clipboard.items.isEmpty {
            Text("Anything you copy shows up here").font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
        } else {
            VStack(spacing: 6) {
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 4) {
                        ForEach(clipboard.items, id: \.self) { item in
                            Button {
                                clipboard.copy(item)
                                copied = item
                            } label: {
                                HStack {
                                    Text(item.trimmingCharacters(in: .whitespacesAndNewlines))
                                        .font(.system(size: 11))
                                        .lineLimit(1)
                                    Spacer()
                                    if copied == item {
                                        Image(systemName: "checkmark").font(.system(size: 9)).foregroundStyle(.green)
                                    }
                                }
                                .padding(.horizontal, 9).padding(.vertical, 5)
                                .background(RoundedRectangle(cornerRadius: 7).fill(.white.opacity(0.07)))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                HStack {
                    Text("Click an item to copy it again").font(.system(size: 9)).foregroundStyle(.white.opacity(0.4))
                    Spacer()
                    Button("Clear") { clipboard.clear() }.buttonStyle(Chip(active: false))
                }
            }
        }
    }
}

// MARK: - Prompter

struct PrompterView: View {
    @AppStorage("prompterText") private var text = ""
    @AppStorage("prompterSpeed") private var speed = 30.0
    @AppStorage("prompterSize") private var fontSize = 20.0
    @State private var playing = false
    @State private var editing = true
    @State private var offset: CGFloat = 0
    private let tick = Timer.publish(every: 1.0 / 60, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 8) {
            Group {
                if editing {
                    TextEditor(text: $text)
                        .font(.system(size: 12))
                        .scrollContentBackground(.hidden)
                        .overlay(alignment: .topLeading) {
                            if text.isEmpty {
                                Text("Paste your script here, then press Play")
                                    .font(.system(size: 12)).foregroundStyle(.white.opacity(0.35))
                                    .padding(.leading, 5).allowsHitTesting(false)
                            }
                        }
                } else {
                    GeometryReader { geo in
                        Text(text)
                            .font(.system(size: fontSize, weight: .semibold))
                            .multilineTextAlignment(.center)
                            .frame(width: geo.size.width)
                            .fixedSize(horizontal: false, vertical: true)
                            .offset(y: geo.size.height * 0.4 - offset)
                    }
                    .clipped()
                    .mask(LinearGradient(colors: [.clear, .white, .white, .clear], startPoint: .top, endPoint: .bottom))
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.white.opacity(0.07)))

            HStack(spacing: 8) {
                Button(playing ? "Pause" : "Play") {
                    editing = false
                    playing.toggle()
                }
                .buttonStyle(Chip(active: true))
                Button("Restart") { offset = 0 }.buttonStyle(Chip(active: false))
                Button("Edit") { playing = false; editing = true }.buttonStyle(Chip(active: editing))
                Spacer()
                Image(systemName: "hare.fill").font(.system(size: 10)).foregroundStyle(.white.opacity(0.5))
                Slider(value: $speed, in: 5...120).controlSize(.mini).frame(width: 90)
                Image(systemName: "textformat.size").font(.system(size: 10)).foregroundStyle(.white.opacity(0.5))
                Slider(value: $fontSize, in: 12...36).controlSize(.mini).frame(width: 70)
            }
        }
        .onReceive(tick) { _ in if playing { offset += speed / 60 } }
    }
}

// MARK: - Terminal

struct TerminalView: View {
    @ObservedObject private var session = TerminalSession.shared
    @State private var command = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    Text(session.output.isEmpty ? "Run quick shell commands (non-interactive)." : session.output)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.white.opacity(session.output.isEmpty ? 0.4 : 0.9))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Color.clear.frame(height: 1).id("end")
                }
                .onChange(of: session.output) { proxy.scrollTo("end", anchor: .bottom) }
            }
            HStack(spacing: 6) {
                Text(session.prompt).foregroundStyle(.green)
                TextField("", text: $command)
                    .textFieldStyle(.plain)
                    .focused($focused)
                    .onSubmit {
                        session.run(command)
                        command = ""
                    }
                if session.busy { ProgressView().controlSize(.mini) }
            }
            .font(.system(size: 11, design: .monospaced))
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.white.opacity(0.07)))
        .onAppear { focused = true }
    }
}

// MARK: - Settings

struct SettingsView: View {
    @ObservedObject private var settings = Settings.shared
    @ObservedObject private var agents = AgentService.shared
    @State private var hookError: String?
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            column("Widgets") {
                ForEach(settings.widgets) { widget in
                    HStack(spacing: 4) {
                        Toggle(widget.title, isOn: binding(widget))
                        Spacer(minLength: 0)
                        arrow("chevron.up") { settings.move(widget, by: -1) }
                        arrow("chevron.down") { settings.move(widget, by: 1) }
                    }
                }
                ForEach(Widget.allCases.filter { !settings.widgets.contains($0) }) { widget in
                    Toggle(widget.title, isOn: binding(widget)).foregroundStyle(.white.opacity(0.55))
                }
                Text("Arrows change the order.").font(.system(size: 9)).foregroundStyle(.white.opacity(0.4))
                label("Tabs in the bar")
                ForEach(Tab.optional, id: \.self) { tab in
                    Toggle(isOn: Binding(get: { !settings.hiddenTabs.contains(tab.rawValue) },
                                         set: { _ in withAnimation(settings.spring) { settings.toggleTab(tab) } })) {
                        Label(tab.title, systemImage: tab.icon)
                    }
                }
            }
            column("Look") {
                label("Accent")
                HStack(spacing: 5) {
                    ForEach(Settings.accents, id: \.self) { name in
                        Button { withAnimation(settings.spring) { settings.accent = name } } label: {
                            swatch(name)
                        }
                        .buttonStyle(Press())
                        .help(name == "album" ? "Match the album art" : name.capitalized)
                    }
                }
                label("Notch tint")
                segments(["Off", "Accent", "Custom"], selected: Settings.tints.firstIndex(of: settings.tint) ?? 0) {
                    settings.tint = Settings.tints[$0]
                }
                if settings.tint == "custom" {
                    HStack(spacing: 6) {
                        Circle().fill(settings.tintColor ?? .white).frame(width: 13, height: 13)
                        VStack(spacing: 2) {
                            Slider(value: $settings.tintHue, in: 0...1).controlSize(.mini)
                            Capsule()
                                .fill(LinearGradient(colors: stride(from: 0.0, through: 1.0, by: 1.0 / 6).map {
                                    Color(hue: $0, saturation: 0.75, brightness: 1)
                                }, startPoint: .leading, endPoint: .trailing))
                                .frame(height: 3)
                        }
                    }
                }
                if settings.tint != "off" {
                    label("Tint strength")
                    Slider(value: $settings.tintStrength, in: 0.1...0.9).controlSize(.mini)
                    Toggle("Tint the closed notch too", isOn: $settings.tintClosed)
                    Text(settings.tint == "custom" ? "Tints the panel, cards, buttons and highlights."
                                                   : "Tints the panel, cards and buttons in your accent colour.")
                        .font(.system(size: 9)).foregroundStyle(.white.opacity(0.4))
                }
                label("Motion")
                segments(Settings.motions.map(\.capitalized), selected: Settings.motions.firstIndex(of: settings.motion) ?? 1) {
                    settings.motion = Settings.motions[$0]
                }
                label("Size")
                segments(Settings.sizes, selected: settings.size) { i in
                    withAnimation(settings.spring) { settings.size = i }
                }
                label("Corner roundness")
                Slider(value: $settings.corner, in: 10...38).controlSize(.mini)
                label("Material")
                segments(["Black", "Frosted", "Liquid Glass"], selected: Settings.styles.firstIndex(of: settings.style) ?? 0) {
                    settings.style = Settings.styles[$0]
                }
                if settings.style != "black" {
                    label("Glass darkness")
                    Slider(value: $settings.glassDim, in: 0...0.85).controlSize(.mini)
                }
                Toggle("Album glow behind player", isOn: $settings.artBackdrop)
            }
            column("Behaviour") {
                Toggle("Open on hover", isOn: $settings.hoverOpen)
                label("Hover delay")
                segments(["None", "Short", "Long"], selected: settings.hoverDelay < 0.1 ? 0 : settings.hoverDelay < 0.3 ? 1 : 2) {
                    settings.hoverDelay = [0, 0.18, 0.4][$0]
                }
                Toggle("Haptic feedback", isOn: $settings.haptics)
                Toggle("Now-playing activity", isOn: $settings.showMediaActivity)
                Toggle("Volume & brightness", isOn: $settings.showHUD)
                Toggle("Downloads activity", isOn: $settings.showDownloads)
                Toggle("Launch at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, on in
                        do { on ? try SMAppService.mainApp.register() : try SMAppService.mainApp.unregister() }
                        catch { launchAtLogin = SMAppService.mainApp.status == .enabled }
                    }
            }
            column("Perch") {
                Toggle("Claude Code approvals", isOn: Binding(get: { agents.hookInstalled },
                                                             set: { hookError = agents.setHook(installed: $0) }))
                Text(hookError ?? "Adds a PermissionRequest hook to ~/.claude/settings.json (a backup is kept).")
                    .font(.system(size: 9)).foregroundStyle(hookError == nil ? .white.opacity(0.45) : .red)
                label("Agent buddy")
                HStack(spacing: 4) {
                    Button("Tower") { BuddyStore.shared.reset(); settings.buddy = "tower" }
                        .buttonStyle(Chip(active: BuddyStore.shared.image == nil && settings.buddy == "tower"))
                    Button("Noodle") { BuddyStore.shared.reset(); settings.buddy = "wyrm" }
                        .buttonStyle(Chip(active: BuddyStore.shared.image == nil && settings.buddy == "wyrm"))
                    Button("Bird") { BuddyStore.shared.reset(); settings.buddy = "bird" }
                        .buttonStyle(Chip(active: BuddyStore.shared.image == nil && settings.buddy == "bird"))
                    Button("Image…") { BuddyStore.shared.choose() }
                        .buttonStyle(Chip(active: BuddyStore.shared.image != nil))
                }
                Button("Quit Perch") { NSApp.terminate(nil) }.buttonStyle(Chip(active: true)).padding(.top, 4)
            }
        }
        .toggleStyle(.checkbox)
        .font(.system(size: 11))
    }

    private func binding(_ widget: Widget) -> Binding<Bool> {
        Binding(get: { settings.widgets.contains(widget) },
                set: { _ in withAnimation(settings.spring) { settings.toggle(widget) } })
    }

    private func column<C: View>(_ title: String, @ViewBuilder content: () -> C) -> some View {
        Card(title: title) {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 6) { content() }
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func label(_ text: String) -> some View {
        Text(text).font(.system(size: 10, weight: .medium)).foregroundStyle(.white.opacity(0.55)).padding(.top, 2)
    }

    private func arrow(_ icon: String, action: @escaping () -> Void) -> some View {
        Button { withAnimation(settings.spring) { action() } } label: {
            Image(systemName: icon).font(.system(size: 8, weight: .bold)).frame(width: 16, height: 16)
                .background(Circle().fill(.white.opacity(0.1)))
        }
        .buttonStyle(Press())
    }

    @ViewBuilder private func swatch(_ name: String) -> some View {
        let selected = settings.accent == name
        Group {
            if name == "album" {
                Circle().fill(AngularGradient(colors: [.pink, .orange, .yellow, .green, .blue, .purple, .pink], center: .center))
            } else {
                Circle().fill(color(name))
            }
        }
        .frame(width: 15, height: 15)
        .overlay(Circle().strokeBorder(.white, lineWidth: selected ? 2 : 0))
        .scaleEffect(selected ? 1.15 : 1)
    }

    private func color(_ name: String) -> Color {
        let saved = settings.accent
        defer { _ = saved }
        switch name {
        case "blue": return Color(red: 0.35, green: 0.62, blue: 1)
        case "purple": return Color(red: 0.72, green: 0.52, blue: 1)
        case "pink": return Color(red: 1, green: 0.47, blue: 0.7)
        case "orange": return Color(red: 1, green: 0.62, blue: 0.25)
        case "green": return Color(red: 0.4, green: 0.9, blue: 0.55)
        default: return .white
        }
    }

    private func segments(_ titles: [String], selected: Int, pick: @escaping (Int) -> Void) -> some View {
        HStack(spacing: 3) {
            ForEach(Array(titles.enumerated()), id: \.offset) { index, title in
                Button(title) { withAnimation(settings.spring) { pick(index) } }
                    .buttonStyle(Chip(active: index == selected))
            }
        }
    }
}
