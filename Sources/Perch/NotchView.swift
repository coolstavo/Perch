import AVFoundation
import SwiftUI

/// Notch outline: flared top corners, rounded bottom corners.
struct NotchShape: Shape {
    var top: CGFloat
    var bottom: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(top, bottom) }
        set { top = newValue.first; bottom = newValue.second }
    }

    func path(in r: CGRect) -> Path {
        let b = max(0, min(bottom, r.height / 2, r.width / 2 - top))
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.minX + top, y: r.minY + top), control: CGPoint(x: r.minX + top, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX + top, y: r.maxY - b))
        p.addQuadCurve(to: CGPoint(x: r.minX + top + b, y: r.maxY), control: CGPoint(x: r.minX + top, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - top - b, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.maxX - top, y: r.maxY - b), control: CGPoint(x: r.maxX - top, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - top, y: r.minY + top))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY), control: CGPoint(x: r.maxX - top, y: r.minY))
        p.closeSubpath()
        return p
    }
}

// MARK: - Motion helpers

private struct BlurFade: ViewModifier {
    var radius: CGFloat
    var opacity: Double
    var y: CGFloat
    var scale: CGFloat
    func body(content: Content) -> some View {
        content.scaleEffect(scale, anchor: .top).blur(radius: radius).opacity(opacity).offset(y: y)
    }
}

extension AnyTransition {
    /// Content melts in and out instead of popping.
    static var blurFade: AnyTransition {
        .modifier(active: BlurFade(radius: 12, opacity: 0, y: 8, scale: 0.96),
                  identity: BlurFade(radius: 0, opacity: 1, y: 0, scale: 1))
    }
}

/// Buttons squish under the pointer.
struct Press: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.84 : 1)
            .animation(.spring(response: 0.24, dampingFraction: 0.55), value: configuration.isPressed)
    }
}

/// Staggered rise-in for the items of a row.
struct Appear: ViewModifier {
    var index: Int
    @State private var shown = false
    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 14)
            .blur(radius: shown ? 0 : 6)
            .onAppear {
                withAnimation(Settings.shared.spring.delay(0.05 + Double(index) * 0.045)) { shown = true }
            }
    }
}

// MARK: - Root

struct NotchRoot: View {
    @ObservedObject var state: NotchState
    @ObservedObject private var settings = Settings.shared
    @ObservedObject private var media = MediaService.shared
    @ObservedObject private var activities = Activities.shared
    @ObservedObject private var timer = TimerService.shared
    @ObservedObject private var agents = AgentService.shared
    @ObservedObject private var demo = Demo.shared

    var body: some View {
        let size = state.isOpen ? state.openSize : state.closedSize
        let shape = NotchShape(top: state.hasNotch || state.isOpen ? 6 : 0,
                               bottom: state.isOpen ? settings.corner : (state.hasNotch ? 10 : size.height / 2))
        ZStack(alignment: .top) {
            background(shape)
            if let tint = settings.tintColor, state.isOpen || settings.tintClosed {
                // A wash of colour over whichever material is chosen, closed notch included.
                shape.fill(tint.opacity(settings.tintStrength))
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
            // Each state is laid out at its own final size and revealed by the growing shape,
            // so nothing reflows or stretches mid-animation.
            if state.isOpen {
                OpenView(state: state)
                    .frame(width: state.openSize.width, height: state.openSize.height)
                    .transition(.asymmetric(insertion: .blurFade,
                                            removal: .opacity.animation(.easeOut(duration: 0.1))))
            } else {
                ClosedView(state: state)
                    .frame(width: state.closedSize.width, height: state.closedSize.height)
                    .transition(.asymmetric(insertion: .opacity.animation(.easeIn(duration: 0.18).delay(0.14)),
                                            removal: .opacity.animation(.easeOut(duration: 0.06))))
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(shape)
        .overlay {
            if state.dropTargeted {
                shape.stroke(settings.accentColor, lineWidth: 2)
            }
        }
        .shadow(color: .black.opacity(state.isOpen ? 0.5 : 0), radius: 18, y: 10)
        // A soft glow of the tint around the notch.
        .shadow(color: (settings.tintColor ?? .clear).opacity(state.isOpen ? 0.45 : settings.tintClosed ? 0.3 : 0),
                radius: state.isOpen ? 26 : 10, y: state.isOpen ? 6 : 2)
        .contentShape(shape)
        .onTapGesture { if !state.isOpen { state.setOpen(true) } }
        .onDrop(of: [.fileURL], isTargeted: $state.dropTargeted) { providers in
            TrayStore.shared.add(providers: providers)
            state.tab = .tray
            state.setOpen(true)
            return true
        }
        .animation(settings.spring, value: settings.corner)
        .animation(settings.spring, value: settings.tint)
        .animation(settings.spring, value: settings.tintClosed)
        .onReceive(NotificationCenter.default.publisher(for: .perchOpenTranslate)) { _ in
            withAnimation(settings.spring) { state.tab = .translate }
        }
        .onChange(of: agents.pending.count) { old, new in
            guard new > old else { return }
            state.holdUntil = Date().addingTimeInterval(15)
            state.tab = .agents
            state.setOpen(true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background { if demo.active { Demo.backdrop } }
        .onReceive(NotificationCenter.default.publisher(for: .perchDemo)) { note in
            let tab = note.object as? String ?? ""
            if let open = Tab(rawValue: tab) {
                state.tab = open
                state.pinned = true
                state.setOpen(true)
            } else {
                state.pinned = false
                state.setOpen(false)
            }
        }
        .environment(\.colorScheme, .dark)
        .tint(settings.accentColor)
    }

    @ViewBuilder
    private func background(_ shape: NotchShape) -> some View {
        switch settings.style {
        case "glass" where state.isOpen:
            // Real Liquid Glass for the open panel. The tint keeps it readable on any backdrop.
            ZStack(alignment: .top) {
                Color.clear.glassEffect(.regular.tint(.black.opacity(settings.glassDim)), in: shape)
                if state.hasNotch {
                    // The physical notch stays hidden behind a solid black cap.
                    NotchShape(top: 6, bottom: 10)
                        .fill(.black)
                        .frame(width: state.notch.width + 12, height: state.notch.height)
                }
            }
        case "frosted" where state.isOpen:
            // A fixed dark blur that does not re-tint itself.
            ZStack {
                FrostedBackdrop().allowsHitTesting(false)
                Color.black.opacity(settings.glassDim)
                shape.stroke(LinearGradient(colors: [.white.opacity(0.0), .white.opacity(0.22)],
                                            startPoint: .top, endPoint: .bottom), lineWidth: 1)
            }
        default:
            shape.fill(.black)
        }
    }
}

struct FrostedBackdrop: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        view.appearance = NSAppearance(named: .darkAqua)
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

// MARK: - Closed (live activities)

/// Things that can be live at the same time in the closed notch.
enum LiveItem: Hashable {
    case media, timer, agents

    static var active: [LiveItem] {
        var items: [LiveItem] = []
        if MediaService.shared.isPlaying, Settings.shared.showMediaActivity { items.append(.media) }
        if TimerService.shared.running { items.append(.timer) }
        if AgentService.shared.workingCount > 0 { items.append(.agents) }
        return items
    }
}

struct ClosedView: View {
    @ObservedObject var state: NotchState
    @ObservedObject private var settings = Settings.shared
    @ObservedObject private var media = MediaService.shared
    @ObservedObject private var activities = Activities.shared
    @ObservedObject private var timer = TimerService.shared
    @ObservedObject private var agents = AgentService.shared

    var body: some View {
        let items = LiveItem.active
        HStack(spacing: 0) {
            leading(items).frame(maxWidth: .infinity, alignment: .leading)
            Color.clear.frame(width: state.hasNotch ? state.notch.width : 6)
            trailing(items).frame(maxWidth: .infinity, alignment: .trailing)
        }
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(.white)
        .padding(.horizontal, 13)
        .frame(maxHeight: .infinity)
    }

    @ViewBuilder private func leading(_ items: [LiveItem]) -> some View {
        if let t = activities.current {
            Image(systemName: t.icon).font(.system(size: 13)).contentTransition(.symbolEffect(.replace))
        } else if !agents.pending.isEmpty {
            AgentIcon(size: 17)
        } else if let first = items.first {
            HStack(spacing: 6) {
                chip(first, leading: true)
                if items.count > 1, first == .media { Bars(color: settings.accentColor, count: 4, height: 12) }
            }
            .transition(.blurFade)
        }
    }

    @ViewBuilder private func trailing(_ items: [LiveItem]) -> some View {
        if let t = activities.current {
            if let p = t.progress {
                ProgressBar(value: p).frame(width: 56, height: 5)
            } else {
                // Results are an icon, plus at most a few characters ("80%", "PNG").
                HStack(spacing: 4) {
                    if !t.text.isEmpty { Text(t.text.prefix(5)).monospacedDigit() }
                    if let badge = t.badge {
                        Image(systemName: badge).font(.system(size: 13)).symbolEffect(.bounce, value: t)
                    }
                }
                .foregroundStyle(t.tint)
            }
        } else if let request = agents.pending.first {
            HStack(spacing: 4) {
                Text(request.tool.prefix(8))
                Image(systemName: "hand.raised.fill")
            }
            .foregroundStyle(.purple)
        } else if items.count == 1, let only = items.first {
            detail(only).transition(.blurFade)
        } else if items.count > 1 {
            HStack(spacing: 9) {
                ForEach(Array(items.dropFirst()), id: \.self) { chip($0, leading: false) }
            }
            .transition(.blurFade)
        }
    }

    /// Compact form: one glyph or a few characters.
    @ViewBuilder private func chip(_ item: LiveItem, leading: Bool) -> some View {
        switch item {
        case .media:
            Artwork(image: media.artwork, size: 20, radius: 5)
        case .timer:
            if leading {
                Image(systemName: "timer").foregroundStyle(.orange)
            } else {
                Text(TimerService.format(timer.remaining)).monospacedDigit().foregroundStyle(.orange)
                    .contentTransition(.numericText())
            }
        case .agents:
            HStack(spacing: 3) {
                AgentBuddy(busy: true, color: agents.waitingCount > 0 ? .purple : settings.accentColor)
                    .frame(width: 22, height: 22)
                Text("\(agents.workingCount)").monospacedDigit().contentTransition(.numericText())
            }
            .foregroundStyle(agents.waitingCount > 0 ? .purple : settings.accentColor)
        }
    }

    /// Roomier form used when only one thing is live.
    @ViewBuilder private func detail(_ item: LiveItem) -> some View {
        switch item {
        case .media:
            Bars(color: settings.accentColor)
        case .timer:
            Text(TimerService.format(timer.remaining)).monospacedDigit().foregroundStyle(.orange)
                .contentTransition(.numericText())
        case .agents:
            Image(systemName: agents.liveSymbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(agents.waitingCount > 0 ? .purple : .white.opacity(0.85))
                .contentTransition(.symbolEffect(.replace))
        }
    }
}

struct ProgressBar: View {
    var value: Double
    var color: Color = .white
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.2))
                Capsule().fill(color).frame(width: geo.size.width * min(max(value, 0), 1))
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: value)
    }
}

/// Continuous equalizer bars.
struct Bars: View {
    var color: Color = .white
    var count = 5
    var height: CGFloat = 14

    var body: some View {
        TimelineView(.animation) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(spacing: 2) {
                ForEach(0..<count, id: \.self) { i in
                    let wave = abs(sin(t * (2.1 + Double(i) * 0.63) + Double(i) * 1.7))
                    Capsule().fill(color).frame(width: 2.5, height: 3 + (height - 3) * wave)
                }
            }
            .frame(height: height)
        }
    }
}

struct Artwork: View {
    var image: NSImage?
    var size: CGFloat
    var radius: CGFloat
    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    LinearGradient(colors: [.white.opacity(0.18), .white.opacity(0.06)], startPoint: .top, endPoint: .bottom)
                    Image(systemName: "music.note").font(.system(size: size * 0.4)).foregroundStyle(.white.opacity(0.6))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

// MARK: - Open

struct OpenView: View {
    @ObservedObject var state: NotchState
    @ObservedObject private var settings = Settings.shared
    @ObservedObject private var system = SystemService.shared
    @ObservedObject private var agents = AgentService.shared
    @Namespace private var tabs

    var body: some View {
        VStack(spacing: 0) {
            header
            ZStack {
                content.id(state.tab).transition(.blurFade)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .padding(.horizontal, 16)
            .padding(.bottom, 14)
            .padding(.top, 4)
            .zIndex(0)
        }
        .foregroundStyle(.white)
    }

    private func select(_ tab: Tab) {
        withAnimation(settings.spring) { state.tab = tab }
    }

    private var header: some View {
        HStack(spacing: 4) {
            ForEach(Tab.allCases.filter { $0 != .settings && !settings.hiddenTabs.contains($0.rawValue) }, id: \.self) { tab in
                HeaderButton(icon: tab.icon, active: state.tab == tab, namespace: tabs,
                             badge: tab == .agents ? agents.pending.count : 0) { select(tab) }
            }
            Spacer()
            if let level = system.batteryLevel {
                Label("\(level)%", systemImage: system.charging ? "bolt.fill" : "battery.75")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
                    .padding(.trailing, 4)
            }
            HeaderButton(icon: state.pinned ? "pin.fill" : "pin", active: false, namespace: nil,
                         tinted: state.pinned) { withAnimation(settings.spring) { state.pinned.toggle() } }
            HeaderButton(icon: Tab.settings.icon, active: state.tab == .settings, namespace: tabs) { select(.settings) }
        }
        .padding(.horizontal, 20)
        .frame(height: state.headerHeight)
        .zIndex(1) // always above tab content for hit-testing
    }

    @ViewBuilder private var content: some View {
        switch state.tab {
        case .nook: NookView()
        case .tray: TrayView()
        case .clipboard: ClipboardView()
        case .prompter: PrompterView()
        case .terminal: TerminalView()
        case .agents: AgentsView()
        case .translate: TranslateTab()
        case .settings: SettingsView()
        }
    }
}

struct HeaderButton: View {
    var icon: String
    var active: Bool
    var namespace: Namespace.ID?
    var tinted = false
    var badge = 0
    var image: NSImage? = nil
    var action: () -> Void
    @ObservedObject private var settings = Settings.shared
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Group {
                if let image {
                    Image(nsImage: image).resizable().frame(width: 15, height: 15)
                        .saturation(active || hover ? 1 : 0.2).opacity(active || hover ? 1 : 0.65)
                } else {
                    Image(systemName: icon)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(active || tinted ? settings.accentColor : .white.opacity(hover ? 0.85 : 0.5))
                        .contentTransition(.symbolEffect(.replace))
                }
            }
                .frame(width: 28, height: 22)
                .background {
                    if active, let namespace {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(settings.accentColor.opacity(0.2))
                            .matchedGeometryEffect(id: "tab", in: namespace)
                    } else if hover {
                        RoundedRectangle(cornerRadius: 7, style: .continuous).fill(.white.opacity(0.08))
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if badge > 0 {
                        Circle().fill(.purple).frame(width: 6, height: 6).offset(x: -3, y: 2)
                    }
                }
                .scaleEffect(hover ? 1.08 : 1)
        }
        .buttonStyle(Press())
        .onHover { h in withAnimation(.spring(response: 0.25, dampingFraction: 0.7)) { hover = h } }
    }
}

struct Card<Content: View>: View {
    var title: String?
    @ViewBuilder var content: Content
    @ObservedObject private var settings = Settings.shared
    @State private var hover = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title {
                Text(title.uppercased())
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.white.opacity(0.4))
            }
            content
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(cardFill.opacity(hover ? 0.1 : 0.07)))
        .background {
            if let tint = settings.tintColor {
                RoundedRectangle(cornerRadius: 14, style: .continuous).fill(tint.opacity(settings.tintStrength * 0.35))
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder((settings.tintColor ?? .white).opacity(hover ? 0.22 : settings.tintColor == nil ? 0.05 : 0.14)))
        .onHover { h in withAnimation(.easeOut(duration: 0.2)) { hover = h } }
    }

    private var cardFill: Color { settings.tintColor == nil ? .white : .white.opacity(0.7) }
}

struct NookView: View {
    @ObservedObject private var settings = Settings.shared

    var body: some View {
        if settings.widgets.isEmpty {
            Text("Turn on widgets in Settings").foregroundStyle(.white.opacity(0.5))
        } else {
            HStack(spacing: 10) {
                ForEach(Array(settings.widgets.enumerated()), id: \.element) { index, widget in
                    view(for: widget)
                        .frame(maxWidth: widget == .media ? .infinity : 220 * widget.units * settings.widthScale)
                        .modifier(Appear(index: index))
                        .transition(.blurFade)
                }
            }
            .animation(settings.spring, value: settings.widgets)
        }
    }

    @ViewBuilder private func view(for widget: Widget) -> some View {
        switch widget {
        case .media: MediaWidget()
        case .calendar: CalendarWidget()
        case .todo: TodoWidget()
        case .timer: TimerWidget()
        case .notes: NotesWidget()
        case .mirror: MirrorWidget()
        case .translate: TranslateWidget()
        }
    }
}

// MARK: - Agent icon

/// Generic marker for agent work.
struct AgentIcon: View {
    var size: CGFloat

    var body: some View {
        Image(systemName: "sparkles").font(.system(size: size * 0.75, weight: .semibold)).foregroundStyle(.purple)
    }
}

// MARK: - Pixel buddy

/// Perch's own pixel critters. They wiggle while agents are working and blink when idle.
struct PixelBuddy: View {
    var busy: Bool
    var color: Color = .orange
    @ObservedObject private var settings = Settings.shared

    // o body · w lighter belly/wing · d eye · h horn/beak · l leg
    /// "Noodle": a little horned wyrm of Perch's own.
    private static let wyrm = (
        rest: [
            ".h.h.........",
            "ooooo........",
            "odooo....oo..",
            "ooooo...oooo.",
            ".owwo..oo..oo",
            ".owwoooo...oo",
            "..owwoo...oo.",
            "...ooo...oo..",
        ],
        move: [
            ".h.h.........",
            "ooooo.....oo.",
            "odooo....oooo",
            "ooooo...oo.oo",
            ".owwo..oo..o.",
            ".owwo.oo.....",
            "..owwooo.....",
            "...oooo......",
        ])
    /// Tokyo Tower in its orange-and-white bands. The beacon and decks light up while agents work.
    /// R orange · W white · Y light
    private static let tower = (
        rest: [
            ".....R.....",
            ".....R.....",
            ".....W.....",
            ".....R.....",
            "....RWR....",
            "....RRR....",
            "...WWWWW...",
            "....RRR....",
            "...R.R.R...",
            "...WR.RW...",
            "..RRRRRRR..",
            "..R..R..R..",
            ".RR.....RR.",
            "RR.......RR",
        ],
        move: [
            ".....Y.....",
            ".....R.....",
            ".....W.....",
            ".....R.....",
            "....RWR....",
            "....RRR....",
            "...WYWYW...",
            "....RRR....",
            "...R.R.R...",
            "...WR.RW...",
            "..RYRYRYR..",
            "..R..R..R..",
            ".RR.....RR.",
            "RR.......RR",
        ])
    private static let bird = (
        rest: [
            "...oooo....",
            "..oooooo...",
            "..ooodoohh.",
            ".oooooooo..",
            "ooowwoooo..",
            ".oowwwooo..",
            "..ooooooo..",
            "...l..l....",
        ],
        move: [
            "...oooo....",
            "..oooooo...",
            "wwooodoohh.",
            ".wwwooooo..",
            "..owooooo..",
            "..ooooooo..",
            "...ooooo...",
            "....l.l....",
        ])

    var body: some View {
        let sprite = settings.buddy == "bird" ? Self.bird : settings.buddy == "wyrm" ? Self.wyrm : Self.tower
        TimelineView(.periodic(from: .now, by: 0.24)) { context in
            let tick = Int(context.date.timeIntervalSinceReferenceDate / 0.24)
            let moving = busy && tick % 2 == 0
            let blink = !busy && tick % 14 == 0
            Canvas { g, size in
                let rows = moving ? sprite.move : sprite.rest
                let columns = CGFloat(rows[0].count), lines = CGFloat(rows.count)
                let cell = min(size.width / columns, size.height / lines)
                let originX = (size.width - cell * columns) / 2
                let originY = (size.height - cell * lines) / 2
                for (y, row) in rows.enumerated() {
                    for (x, ch) in row.enumerated() where ch != "." {
                        let fill: Color
                        switch ch {
                        case "w": fill = color.opacity(0.5)
                        case "d": fill = blink ? color : .black
                        case "h": fill = .yellow
                        case "l": fill = Color(white: 0.7)
                        case "R": fill = Color(red: 1, green: 0.36, blue: 0.16)
                        case "W": fill = .white
                        case "Y": fill = Color(red: 1, green: 0.9, blue: 0.45)
                        default: fill = color
                        }
                        g.fill(Path(CGRect(x: originX + CGFloat(x) * cell, y: originY + CGFloat(y) * cell,
                                           width: cell + 0.3, height: cell + 0.3)), with: .color(fill))
                    }
                }
            }
        }
    }
}

// MARK: - Custom buddy image

/// Lets you swap the pixel bird for any picture of your own (kept in Application Support/Perch).
final class BuddyStore: ObservableObject {
    static let shared = BuddyStore()
    @Published var image: NSImage?

    private var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Perch")
    }

    private var saved: URL? {
        (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil))?
            .first { $0.deletingPathExtension().lastPathComponent == "buddy" }
    }

    private init() { image = saved.flatMap { NSImage(contentsOf: $0) }.map(Self.cutOut) }

    func choose() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .gif, .jpeg, .tiff, .svg]
        panel.message = "Pick a picture to use as the agent buddy"
        guard panel.runModal() == .OK, let url = panel.url, let picked = NSImage(contentsOf: url) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if let old = saved { try? FileManager.default.removeItem(at: old) }
        try? FileManager.default.copyItem(at: url, to: folder.appendingPathComponent("buddy." + url.pathExtension))
        image = Self.cutOut(picked)
    }

    /// Makes a plain background transparent (flood-filled in from the edges, so matching colours
    /// inside the picture survive) and trims the empty margin, so any picture sits cleanly in the notch.
    static func cutOut(_ image: NSImage) -> NSImage {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              cg.width * cg.height <= 16_000_000 else { return image }
        let w = cg.width, h = cg.height
        var px = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return image }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))

        // Only key out the background when it is opaque and all four corners agree on its colour.
        let corners = [0, w - 1, (h - 1) * w, h * w - 1].map { $0 * 4 }
        let bg = (Int(px[0]), Int(px[1]), Int(px[2]))
        func matches(_ i: Int) -> Bool {
            px[i + 3] > 250 && abs(Int(px[i]) - bg.0) + abs(Int(px[i + 1]) - bg.1) + abs(Int(px[i + 2]) - bg.2) < 30
        }
        if corners.allSatisfy(matches) {
            var stack: [Int32] = []
            for x in 0..<w { stack.append(Int32(x)); stack.append(Int32((h - 1) * w + x)) }
            for y in 0..<h { stack.append(Int32(y * w)); stack.append(Int32(y * w + w - 1)) }
            while let top = stack.popLast() {
                let p = Int(top), i = p * 4
                guard matches(i) else { continue }
                px[i] = 0; px[i + 1] = 0; px[i + 2] = 0; px[i + 3] = 0
                let x = p % w
                if x > 0 { stack.append(Int32(p - 1)) }
                if x < w - 1 { stack.append(Int32(p + 1)) }
                if p >= w { stack.append(Int32(p - w)) }
                if p < (h - 1) * w { stack.append(Int32(p + w)) }
            }
        }

        // Trim to what is left.
        var minX = w, minY = h, maxX = -1, maxY = -1
        for y in 0..<h {
            for x in 0..<w where px[(y * w + x) * 4 + 3] > 8 {
                minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        guard maxX >= minX, let full = ctx.makeImage(),
              let cropped = full.cropping(to: CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1))
        else { return image }
        return NSImage(cgImage: cropped, size: NSSize(width: cropped.width, height: cropped.height))
    }

    func reset() {
        if let old = saved { try? FileManager.default.removeItem(at: old) }
        image = nil
    }
}

/// The agent buddy: your own picture if you chose one, otherwise the pixel bird.
struct AgentBuddy: View {
    var busy: Bool
    var color: Color = .orange
    @ObservedObject private var store = BuddyStore.shared

    var body: some View {
        if let image = store.image {
            TimelineView(.periodic(from: .now, by: 0.22)) { context in
                let up = busy && Int(context.date.timeIntervalSinceReferenceDate / 0.22) % 2 == 0
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.none) // keeps pixel art crisp
                    .aspectRatio(contentMode: .fit)
                    .offset(y: up ? -1.5 : 0)
            }
        } else {
            PixelBuddy(busy: busy, color: color)
        }
    }
}

