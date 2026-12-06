import AppKit
import SwiftUI

// MARK: - Model

enum Tab: String, CaseIterable {
    case nook, tray, clipboard, prompter, terminal, agents, translate, settings

    var title: String { self == .nook ? "Nook" : rawValue.capitalized }

    /// Tabs you can hide from the bar (Nook and Settings always stay).
    static let optional: [Tab] = [.tray, .clipboard, .prompter, .terminal, .agents, .translate]

    var icon: String {
        switch self {
        case .nook: return "square.grid.2x2.fill"
        case .tray: return "tray.fill"
        case .clipboard: return "doc.on.clipboard.fill"
        case .prompter: return "text.alignleft"
        case .terminal: return "terminal.fill"
        case .agents: return "sparkles"
        case .translate: return "character.bubble.fill"
        case .settings: return "gearshape.fill"
        }
    }
}

enum Widget: String, CaseIterable, Identifiable {
    case media, calendar, todo, timer, notes, mirror, translate
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    /// Relative width in the Nook row.
    var units: CGFloat { self == .media ? 1.9 : self == .translate ? 1.35 : 1 }
}

final class Settings: ObservableObject {
    static let shared = Settings()
    static let accents = ["album", "white", "blue", "purple", "pink", "orange", "green"]
    static let motions = ["snappy", "smooth", "bouncy"]
    static let sizes = ["S", "M", "L"]
    static let styles = ["black", "frosted", "glass"]
    static let tints = ["off", "accent", "custom"]
    private let d = UserDefaults.standard

    @Published var glass: Bool { didSet { d.set(glass, forKey: "glass") } }
    @Published var hoverOpen: Bool { didSet { d.set(hoverOpen, forKey: "hoverOpen") } }
    @Published var showMediaActivity: Bool { didSet { d.set(showMediaActivity, forKey: "mediaActivity") } }
    @Published var showHUD: Bool { didSet { d.set(showHUD, forKey: "hud") } }
    @Published var showDownloads: Bool { didSet { d.set(showDownloads, forKey: "downloads") } }
    @Published var showLyrics: Bool { didSet { d.set(showLyrics, forKey: "lyrics") } }
    @Published var haptics: Bool { didSet { d.set(haptics, forKey: "haptics") } }
    @Published var artBackdrop: Bool { didSet { d.set(artBackdrop, forKey: "artBackdrop") } }
    @Published var accent: String { didSet { d.set(accent, forKey: "accent") } }
    @Published var motion: String { didSet { d.set(motion, forKey: "motion") } }
    @Published var buddy: String { didSet { d.set(buddy, forKey: "buddy") } }
    /// "black", "frosted" (fixed dark blur) or "glass" (real Liquid Glass, open and closed).
    @Published var style: String { didSet { d.set(style, forKey: "style") } }
    @Published var hiddenTabs: [String] { didSet { d.set(hiddenTabs, forKey: "hiddenTabs") } }
    @Published var size: Int { didSet { d.set(size, forKey: "size") } }
    @Published var corner: Double { didSet { d.set(corner, forKey: "corner") } }
    @Published var glassDim: Double { didSet { d.set(glassDim, forKey: "glassDim") } }
    @Published var hoverDelay: Double { didSet { d.set(hoverDelay, forKey: "hoverDelay") } }
    /// Colour wash over all of Perch (panel, cards, buttons, closed notch):
    /// "off", "accent" (follows the accent colour) or "custom" (tintHue, which then also replaces the accent).
    @Published var tint: String { didSet { d.set(tint, forKey: "tint") } }
    @Published var tintHue: Double { didSet { d.set(tintHue, forKey: "tintHue") } }
    @Published var tintStrength: Double { didSet { d.set(tintStrength, forKey: "tintStrength") } }
    /// Also tint the closed notch, not only the open panel.
    @Published var tintClosed: Bool { didSet { d.set(tintClosed, forKey: "tintClosed") } }
    @Published var widgets: [Widget] { didSet { d.set(widgets.map(\.rawValue), forKey: "widgets") } }

    private init() {
        d.register(defaults: ["hoverOpen": true, "mediaActivity": true, "hud": true, "haptics": true,
                              "artBackdrop": true, "accent": "album", "motion": "smooth", "size": 1, "corner": 24.0, "glassDim": 0.5,
                              "tint": "off", "tintHue": 0.6, "tintStrength": 0.35, "tintClosed": true])
        glass = d.bool(forKey: "glass")
        hoverOpen = d.bool(forKey: "hoverOpen")
        showMediaActivity = d.bool(forKey: "mediaActivity")
        showHUD = d.bool(forKey: "hud")
        showDownloads = d.bool(forKey: "downloads")
        showLyrics = d.bool(forKey: "lyrics")
        haptics = d.bool(forKey: "haptics")
        artBackdrop = d.bool(forKey: "artBackdrop")
        accent = d.string(forKey: "accent") ?? "album"
        motion = d.string(forKey: "motion") ?? "smooth"
        buddy = d.string(forKey: "buddy") ?? "tower"
        style = d.string(forKey: "style") ?? (d.bool(forKey: "glass") ? "glass" : "black")
        hiddenTabs = d.stringArray(forKey: "hiddenTabs") ?? []
        size = min(max(d.integer(forKey: "size"), 0), 2)
        corner = d.double(forKey: "corner")
        glassDim = d.double(forKey: "glassDim")
        hoverDelay = d.double(forKey: "hoverDelay")
        tint = d.string(forKey: "tint") ?? "off"
        tintHue = d.double(forKey: "tintHue")
        tintStrength = d.double(forKey: "tintStrength")
        tintClosed = d.bool(forKey: "tintClosed")
        let saved = (d.stringArray(forKey: "widgets") ?? []).compactMap(Widget.init(rawValue:))
        widgets = d.object(forKey: "widgets") == nil ? [.media, .calendar, .todo, .timer] : saved
    }

    /// The one spring every notch animation uses.
    var spring: Animation {
        switch motion {
        case "snappy": return .spring(response: 0.28, dampingFraction: 0.88)
        case "bouncy": return .spring(response: 0.46, dampingFraction: 0.66)
        default: return .spring(response: 0.42, dampingFraction: 0.84)
        }
    }

    /// The colour Perch highlights things in. With a custom notch tint, the whole UI follows that colour.
    var accentColor: Color {
        tint == "custom" ? customTint : pickedAccent
    }

    private var customTint: Color { Color(hue: tintHue, saturation: 0.75, brightness: 1) }

    /// The accent chosen in Settings, before any custom tint.
    var pickedAccent: Color {
        switch accent {
        case "album": return MediaService.shared.tint
        case "blue": return Color(red: 0.35, green: 0.62, blue: 1)
        case "purple": return Color(red: 0.72, green: 0.52, blue: 1)
        case "pink": return Color(red: 1, green: 0.47, blue: 0.7)
        case "orange": return Color(red: 1, green: 0.62, blue: 0.25)
        case "green": return Color(red: 0.4, green: 0.9, blue: 0.55)
        default: return .white
        }
    }

    /// The colour of the notch tint, or nil when it is off.
    var tintColor: Color? {
        switch tint {
        case "accent": return pickedAccent
        case "custom": return customTint
        default: return nil
        }
    }

    var contentHeight: CGFloat { [176, 212, 256][size] }
    var widthScale: CGFloat { [0.92, 1, 1.14][size] }

    func toggleTab(_ tab: Tab) {
        if hiddenTabs.contains(tab.rawValue) { hiddenTabs.removeAll { $0 == tab.rawValue } }
        else { hiddenTabs.append(tab.rawValue) }
    }

    func toggle(_ w: Widget) {
        if widgets.contains(w) { widgets.removeAll { $0 == w } } else { widgets.append(w) }
    }

    func move(_ w: Widget, by offset: Int) {
        guard let i = widgets.firstIndex(of: w), widgets.indices.contains(i + offset) else { return }
        widgets.swapAt(i, i + offset)
    }
}

/// Per-display notch state.
final class NotchState: ObservableObject {
    @Published var isOpen = false
    @Published var tab: Tab = .nook
    @Published var pinned = false
    @Published var dropTargeted = false
    @Published var hovering = false
    /// Keeps the panel open without the pointer (used when an approval arrives).
    var holdUntil = Date.distantPast

    let notch: CGSize
    let hasNotch: Bool
    let screenWidth: CGFloat

    init(screen: NSScreen) {
        screenWidth = screen.frame.width
        if screen.safeAreaInsets.top > 0,
           let l = screen.auxiliaryTopLeftArea, let r = screen.auxiliaryTopRightArea {
            hasNotch = true
            notch = CGSize(width: screen.frame.width - l.width - r.width, height: screen.safeAreaInsets.top)
        } else {
            hasNotch = false
            notch = CGSize(width: 180, height: 7)
        }
    }

    var headerHeight: CGFloat { hasNotch ? max(notch.height, 30) : 34 }

    var openSize: CGSize {
        let s = Settings.shared
        let units = max(s.widgets.reduce(0) { $0 + $1.units }, 1)
        // Same width on every tab: a narrower tab would leave the pointer outside and close the panel.
        let w = max(660, units * 206 + 40)
        return CGSize(width: min(w * s.widthScale, screenWidth - 40, 1340), height: headerHeight + (tab == .translate ? 452 : s.contentHeight))
    }

    var closedSize: CGSize {
        let bump: CGFloat = hovering ? 1 : 0
        let transient = Activities.shared.current
        let approval = !AgentService.shared.pending.isEmpty
        let items = LiveItem.active
        // Space on both sides of the notch for whatever is live.
        let wings: CGFloat
        if let transient { wings = transient.progress != nil ? 170 : 104 }
        else if approval { wings = 150 }
        else {
            switch items.count {
            case 0: wings = 0
            case 1: wings = 92
            case 2: wings = 156
            default: wings = 204
            }
        }
        if hasNotch {
            return CGSize(width: notch.width + 12 + wings + bump * 14, height: notch.height + bump * 4)
        }
        if wings > 0 { return CGSize(width: 110 + wings + bump * 12, height: 28 + bump * 2) }
        return CGSize(width: notch.width + bump * 30, height: notch.height + bump * 5)
    }

    func setOpen(_ open: Bool) {
        guard open != isOpen else { return }
        if open, Settings.shared.haptics {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
        withAnimation(Settings.shared.spring) {
            isOpen = open
            hovering = false
        }
    }
}

// MARK: - Window

final class NotchPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class NotchController {
    let screen: NSScreen
    let state: NotchState
    let panel: NotchPanel
    private var closeWork: DispatchWorkItem?
    private var hoverStart: Date?
    private var dragCount = NSPasteboard(name: .drag).changeCount
    /// A pop-up menu from the panel is open: the pointer leaves the panel, but it must not close.
    static var menuOpen = false

    init(screen: NSScreen) {
        self.screen = screen
        state = NotchState(screen: screen)
        let size = CGSize(width: min(screen.frame.width, 1400), height: min(screen.frame.height, 700))
        let frame = CGRect(x: screen.frame.midX - size.width / 2, y: screen.frame.maxY - size.height,
                           width: size.width, height: size.height)
        panel = NotchPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                           backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        // Only take keyboard focus when a text field is clicked, so closing never has to re-order the window.
        panel.becomesKeyOnlyIfNeeded = true
        panel.contentView = FirstMouseHostingView(rootView: NotchRoot(state: state))
        panel.setFrame(frame, display: true)
        panel.orderFrontRegardless()
    }

    func close() { panel.orderOut(nil) }

    private func rect(_ s: CGSize) -> CGRect {
        CGRect(x: screen.frame.midX - s.width / 2, y: screen.frame.maxY - s.height, width: s.width, height: s.height)
    }

    /// Called ~30×/s. Drives hover open/close and click-through outside the notch.
    func tick() {
        let p = NSEvent.mouseLocation
        let down = NSEvent.pressedMouseButtons & 1 == 1
        let dragPB = NSPasteboard(name: .drag).changeCount
        if !down { dragCount = dragPB }
        let dragging = down && dragPB != dragCount

        if state.isOpen {
            hoverStart = nil
            let inside = rect(state.openSize).insetBy(dx: -14, dy: -14).contains(p)
            panel.ignoresMouseEvents = !inside
            if inside {
                closeWork?.cancel(); closeWork = nil
            } else if !state.pinned, !down, closeWork == nil, Date() > state.holdUntil, !Self.menuOpen {
                let work = DispatchWorkItem { [weak self] in self?.collapse() }
                closeWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
            }
        } else {
            var r = rect(state.closedSize).insetBy(dx: -4, dy: -3)
            r.size.height += 8 // include the very top edge of the screen
            let inside = r.contains(p)
            panel.ignoresMouseEvents = !inside
            if state.hovering != inside {
                withAnimation(Settings.shared.spring) { state.hovering = inside }
            }
            if !inside { hoverStart = nil }
            if inside, dragging {
                state.tab = .tray
                state.setOpen(true)
            } else if inside, !down, Settings.shared.hoverOpen {
                let start = hoverStart ?? Date()
                hoverStart = start
                if Date().timeIntervalSince(start) >= Settings.shared.hoverDelay { state.setOpen(true) }
            }
        }
    }

    private func collapse() {
        closeWork = nil
        state.setOpen(false)
        // Hand keyboard focus back to the frontmost app once the animation is done.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self, !self.state.isOpen, self.panel.isKeyWindow else { return }
            self.panel.orderOut(nil)
            self.panel.orderFrontRegardless()
        }
    }
}

// MARK: - App delegate

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controllers: [NotchController] = []
    private var statusItem: NSStatusItem!
    private var timer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "bird.fill", accessibilityDescription: "Perch")
        let menu = NSMenu()
        menu.addItem(withTitle: "Quit Perch", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        statusItem.menu = menu

        MediaService.shared.start()
        SystemService.shared.start()
        ClipboardService.shared.start()
        BluetoothService.shared.start()
        AgentService.shared.start()
        DownloadsService.shared.start()

        NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: .main) { _ in
            NotchController.menuOpen = true
        }
        NotificationCenter.default.addObserver(forName: NSMenu.didEndTrackingNotification, object: nil, queue: .main) { _ in
            NotchController.menuOpen = false
        }
        rebuild()
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in self?.rebuild() }
        let t = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            self?.controllers.forEach { $0.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func rebuild() {
        controllers.forEach { $0.close() }
        controllers = NSScreen.screens.map(NotchController.init(screen:))
    }
}
