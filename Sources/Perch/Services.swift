import AppKit
import AudioToolbox
import CoreAudio
import EventKit
import IOBluetooth
import IOKit.ps
import SwiftUI

// MARK: - Transient live activities (volume, battery, bluetooth, timer done)

struct Transient: Equatable {
    var icon: String
    /// Keep this to a few characters ("80%", "PNG"); longer messages belong in a badge icon.
    var text: String
    var progress: Double?
    /// Small result icon shown on the right, e.g. a checkmark.
    var badge: String?
    var tint: Color = .white
}

final class Activities: ObservableObject {
    static let shared = Activities()
    @Published var current: Transient?
    private var token = 0

    func show(icon: String, text: String = "", progress: Double? = nil, seconds: Double = 2.2,
              badge: String? = nil, tint: Color = .white) {
        token += 1
        let mine = token
        withAnimation(Settings.shared.spring) {
            current = Transient(icon: icon, text: text, progress: progress, badge: badge, tint: tint)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            guard let self, self.token == mine else { return }
            withAnimation(Settings.shared.spring) { self.current = nil }
        }
    }
}

// MARK: - Media (Spotify and Music via AppleScript)

final class MediaService: ObservableObject {
    static let shared = MediaService()

    @Published var source: String?
    @Published var title = ""
    @Published var artist = ""
    @Published var album = ""
    @Published var tint: Color = .white
    @Published var artwork: NSImage?
    @Published var isPlaying = false
    @Published var duration: Double = 0
    @Published var position: Double = 0
    @Published var denied = false
    private var positionDate = Date()

    /// Position interpolated between polls.
    var livePosition: Double {
        isPlaying ? min(duration, position + Date().timeIntervalSince(positionDate)) : position
    }

    private let queue = DispatchQueue(label: "perch.media")
    private var busy = false
    private var artKey = ""
    private let players = [("Spotify", "com.spotify.client"), ("Music", "com.apple.Music")]
    private let sep = "|||"

    private struct Info {
        var app: String, title: String, artist: String, album: String, artURL: String
        var duration: Double, position: Double, playing: Bool
    }

    func start() {
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.poll() }
        RunLoop.main.add(t, forMode: .common)
        poll()
    }

    /// Demo mode shows a made-up track instead of what is really playing.
    var demo = false

    private func poll() {
        guard !busy, !demo else { return }
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        let apps = players.filter { running.contains($0.1) }.map(\.0)
        guard !apps.isEmpty else {
            if source != nil { source = nil; isPlaying = false; artwork = nil; artKey = "" }
            return
        }
        busy = true
        queue.async {
            var best: Info?
            for app in apps {
                guard let info = self.query(app) else { continue }
                if info.playing { best = info; break }
                if best == nil { best = info }
            }
            DispatchQueue.main.async {
                self.busy = false
                self.apply(best)
            }
        }
    }

    private func execute(_ source: String) -> NSAppleEventDescriptor? {
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        if let code = error?[NSAppleScript.errorNumber] as? Int, code == -1743 {
            DispatchQueue.main.async { self.denied = true }
        }
        return error == nil ? result : nil
    }

    private func query(_ app: String) -> Info? {
        let art = app == "Spotify" ? "(artwork url of t)" : "\"\""
        let dur = app == "Spotify" ? "((duration of t) / 1000)" : "(duration of t)"
        let script = """
        tell application "\(app)"
          if player state is stopped then return "stopped"
          set t to current track
          return (name of t) & "\(sep)" & (artist of t) & "\(sep)" & (album of t) & "\(sep)" & \(art) & "\(sep)" & \(dur) & "\(sep)" & (player position) & "\(sep)" & (player state as string)
        end tell
        """
        guard let parts = execute(script)?.stringValue?.components(separatedBy: sep), parts.count == 7 else { return nil }
        func num(_ s: String) -> Double { Double(s.replacingOccurrences(of: ",", with: ".")) ?? 0 }
        return Info(app: app, title: parts[0], artist: parts[1], album: parts[2], artURL: parts[3],
                    duration: num(parts[4]), position: num(parts[5]), playing: parts[6].contains("playing"))
    }

    private func apply(_ info: Info?) {
        guard !demo else { return } // a check already in flight must not overwrite the demo track
        guard let info else {
            source = nil; isPlaying = false
            return
        }
        denied = false
        source = info.app
        title = info.title
        artist = info.artist
        album = info.album
        duration = info.duration
        position = info.position
        positionDate = Date()
        if isPlaying != info.playing {
            withAnimation(Settings.shared.spring) { isPlaying = info.playing }
        }
        let key = info.app + info.title + info.album
        if key != artKey {
            artKey = key
            loadArtwork(info, key: key)
        }
    }

    private func loadArtwork(_ info: Info, key: String) {
        queue.async {
            var image: NSImage?
            if info.app == "Spotify", let url = URL(string: info.artURL), let data = try? Data(contentsOf: url) {
                image = NSImage(data: data)
            } else if info.app == "Music",
                      let data = self.execute("tell application \"Music\" to get data of artwork 1 of current track")?.data {
                image = NSImage(data: data)
            }
            let tint = image.map(Self.tint(of:)) ?? .white
            DispatchQueue.main.async {
                guard self.artKey == key, !self.demo else { return }
                withAnimation(.easeInOut(duration: 0.5)) {
                    self.artwork = image
                    self.tint = tint
                }
            }
        }
    }

    /// A bright accent pulled from the artwork's average colour.
    private static func tint(of image: NSImage) -> Color {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return .white }
        var px = [UInt8](repeating: 0, count: 4)
        guard let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return .white }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        let color = NSColor(deviceRed: CGFloat(px[0]) / 255, green: CGFloat(px[1]) / 255, blue: CGFloat(px[2]) / 255, alpha: 1)
        var h: CGFloat = 0, sat: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getHue(&h, saturation: &sat, brightness: &b, alpha: &a)
        if sat < 0.1 { return .white }
        return Color(hue: Double(h), saturation: Double(min(max(sat * 1.3, 0.45), 0.8)), brightness: 1)
    }

    var bundleID: String? { players.first { $0.0 == source }?.1 }

    private func command(_ text: String) {
        guard let app = source else { return }
        queue.async {
            _ = self.execute("tell application \"\(app)\" to \(text)")
            DispatchQueue.main.async { self.poll() }
        }
    }

    func playPause() { isPlaying.toggle(); command("playpause") }
    func next() { command("next track") }
    func previous() { command("previous track") }
    func seek(_ seconds: Double) { position = seconds; positionDate = Date(); command("set player position to \(Int(seconds))") }
}

// MARK: - Calendar

final class CalendarService: ObservableObject {
    static let shared = CalendarService()
    @Published var events: [EKEvent] = []
    @Published var authorized = EKEventStore.authorizationStatus(for: .event) == .fullAccess
    private let store = EKEventStore()
    private var started = false

    func start() {
        guard !started else { return }
        started = true
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            self?.reload()
        }
        let t = Timer(timeInterval: 60, repeats: true) { [weak self] _ in self?.reload() }
        RunLoop.main.add(t, forMode: .common)
        if authorized { reload() }
    }

    func requestAccess() {
        store.requestFullAccessToEvents { granted, _ in
            DispatchQueue.main.async {
                self.authorized = granted
                self.reload()
            }
        }
    }

    @Published var day = Calendar.current.startOfDay(for: Date())

    func select(_ date: Date) {
        day = Calendar.current.startOfDay(for: date)
        reload()
    }

    func reload() {
        guard authorized else { return }
        let cal = Calendar.current
        let now = Date()
        if day < cal.startOfDay(for: now) { day = cal.startOfDay(for: now) }
        let start = cal.isDateInToday(day) ? now : day
        let end = cal.date(byAdding: .day, value: 1, to: day)!
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        events = store.events(matching: predicate)
            .filter { $0.endDate > now }
            .sorted { $0.startDate < $1.startDate }
    }
}

// MARK: - Volume, brightness, battery

final class SystemService: ObservableObject {
    static let shared = SystemService()
    @Published var batteryLevel: Int?
    @Published var charging = false

    private var lastVolume: Float?
    private var lastMuted: Bool?
    private var lastBrightness: Float?
    private var tickCount = 0

    private typealias BrightnessFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private lazy var getBrightness: BrightnessFn? = {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW),
              let sym = dlsym(handle, "DisplayServicesGetBrightness") else { return nil }
        return unsafeBitCast(sym, to: BrightnessFn.self)
    }()

    func start() {
        let t = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
    }

    private func tick() {
        let hud = Settings.shared.showHUD
        if let (volume, muted) = outputVolume() {
            if let last = lastVolume, let lastM = lastMuted, abs(last - volume) > 0.004 || lastM != muted, hud {
                let icon = muted || volume == 0 ? "speaker.slash.fill"
                    : volume < 0.34 ? "speaker.wave.1.fill" : volume < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
                Activities.shared.show(icon: icon, progress: muted ? 0 : Double(volume), seconds: 1.6)
            }
            lastVolume = volume; lastMuted = muted
        }
        var b: Float = 0
        if let fn = getBrightness, fn(CGMainDisplayID(), &b) == 0 {
            if let last = lastBrightness, abs(last - b) > 0.004, hud {
                Activities.shared.show(icon: "sun.max.fill", progress: Double(b), seconds: 1.6)
            }
            lastBrightness = b
        }
        tickCount += 1
        if tickCount % 15 == 1 { readBattery() }
    }

    private func outputVolume() -> (Float, Bool)? {
        var device = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &device) == noErr
        else { return nil }
        var volume = Float32(0)
        size = UInt32(MemoryLayout<Float32>.size)
        addr = AudioObjectPropertyAddress(mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                                          mScope: kAudioDevicePropertyScopeOutput,
                                          mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &volume) == noErr else { return nil }
        var mute = UInt32(0)
        size = UInt32(MemoryLayout<UInt32>.size)
        addr.mSelector = kAudioDevicePropertyMute
        _ = AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &mute)
        return (volume, mute != 0)
    }

    private func readBattery() {
        let snapshot = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        let list = IOPSCopyPowerSourcesList(snapshot).takeRetainedValue() as [CFTypeRef]
        for source in list {
            guard let d = IOPSGetPowerSourceDescription(snapshot, source)?.takeUnretainedValue() as? [String: Any],
                  let level = d[kIOPSCurrentCapacityKey] as? Int else { continue }
            let nowCharging = (d[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
            if batteryLevel != nil, nowCharging != charging {
                Activities.shared.show(icon: nowCharging ? "battery.100.bolt" : "battery.75",
                                       text: "\(level)%", seconds: 3, tint: nowCharging ? .green : .white)
            } else if let old = batteryLevel, !nowCharging, old > 20, level <= 20 {
                Activities.shared.show(icon: "battery.25", text: "\(level)%", seconds: 4, tint: .red)
            }
            batteryLevel = level
            charging = nowCharging
            return
        }
    }
}

// MARK: - Bluetooth connect / disconnect

final class BluetoothService: NSObject {
    static let shared = BluetoothService()
    private var startedAt = Date()
    private var notification: IOBluetoothUserNotification?
    private var thread: Thread?

    func start() {
        // Off for automated screenshot runs, where macOS would cover the screen with a permission prompt.
        guard !UserDefaults.standard.bool(forKey: "skipBluetooth") else { return }
        startedAt = Date()
        // Registering can wait a long time, or for good on a Mac without Bluetooth, which froze Perch at launch.
        // So it runs on a thread of its own, whose run loop also receives the notifications.
        let thread = Thread { [weak self] in
            guard let self else { return }
            self.notification = IOBluetoothDevice.register(forConnectNotifications: self,
                                                           selector: #selector(self.connected(_:device:)))
            RunLoop.current.add(NSMachPort(), forMode: .default) // keeps the run loop alive
            RunLoop.current.run()
        }
        thread.name = "perch.bluetooth"
        thread.qualityOfService = .utility
        thread.start()
        self.thread = thread
    }

    private func show(_ device: IOBluetoothDevice, badge: String, tint: Color) {
        let icon = icon(for: device)
        DispatchQueue.main.async {
            Activities.shared.show(icon: icon, seconds: 3, badge: badge, tint: tint)
        }
    }

    private func icon(for device: IOBluetoothDevice) -> String {
        let name = (device.name ?? "").lowercased()
        if name.contains("airpods max") { return "airpodsmax" }
        if name.contains("airpods pro") { return "airpodspro" }
        if name.contains("airpods") { return "airpods" }
        if device.deviceClassMajor == 4 { return "headphones" } // audio
        if name.contains("keyboard") { return "keyboard" }
        if name.contains("mouse") || name.contains("trackpad") { return "computermouse" }
        return "dot.radiowaves.left.and.right"
    }

    @objc private func connected(_ note: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        device.register(forDisconnectNotification: self, selector: #selector(disconnected(_:device:)))
        // Registration replays already-connected devices; ignore those.
        guard Date().timeIntervalSince(startedAt) > 3 else { return }
        show(device, badge: "checkmark.circle.fill", tint: .green)
    }

    @objc private func disconnected(_ note: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        note.unregister()
        show(device, badge: "xmark.circle.fill", tint: .red)
    }
}

// MARK: - Clipboard history

final class ClipboardService: ObservableObject {
    static let shared = ClipboardService()
    @Published var items: [String] = UserDefaults.standard.stringArray(forKey: "clipboard") ?? []
    private var count = NSPasteboard.general.changeCount

    func start() {
        let t = Timer(timeInterval: 0.7, repeats: true) { [weak self] _ in self?.check() }
        RunLoop.main.add(t, forMode: .common)
    }

    private func check() {
        let pb = NSPasteboard.general
        guard pb.changeCount != count else { return }
        count = pb.changeCount
        guard let s = pb.string(forType: .string), !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        items.removeAll { $0 == s }
        items.insert(s, at: 0)
        if items.count > 40 { items.removeLast(items.count - 40) }
        UserDefaults.standard.set(items, forKey: "clipboard")
    }

    func copy(_ s: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(s, forType: .string)
    }

    func clear() {
        items = []
        UserDefaults.standard.set(items, forKey: "clipboard")
    }
}

// MARK: - File tray

final class TrayStore: ObservableObject {
    static let shared = TrayStore()
    @Published var files: [URL] = [] {
        didSet { UserDefaults.standard.set(files.map(\.path), forKey: "tray") }
    }

    private init() {
        files = (UserDefaults.standard.stringArray(forKey: "tray") ?? [])
            .filter { FileManager.default.fileExists(atPath: $0) }
            .map { URL(fileURLWithPath: $0) }
    }

    func add(_ urls: [URL]) {
        for url in urls where !files.contains(url) { files.append(url) }
    }

    func add(providers: [NSItemProvider]) {
        for provider in providers {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url, url.isFileURL else { return }
                DispatchQueue.main.async { self.add([url]) }
            }
        }
    }

    func pasteFromClipboard() {
        let urls = NSPasteboard.general.readObjects(forClasses: [NSURL.self],
                                                    options: [.urlReadingFileURLsOnly: true]) as? [URL]
        add(urls ?? [])
    }

    func airDrop(_ urls: [URL]) {
        NSSharingService(named: .sendViaAirDrop)?.perform(withItems: urls)
    }
}

// MARK: - Timer / pomodoro

final class TimerService: ObservableObject {
    static let shared = TimerService()
    @Published var total: Int = 25 * 60
    @Published var remaining: Int = 25 * 60
    @Published var running = false
    @Published var onBreak = false
    @Published var sessions = 0
    @Published var pomodoro = UserDefaults.standard.bool(forKey: "pomodoro") {
        didSet { UserDefaults.standard.set(pomodoro, forKey: "pomodoro") }
    }
    private var timer: Timer?
    private var endDate = Date()

    var progress: Double { total > 0 ? 1 - Double(remaining) / Double(total) : 0 }
    var label: String { pomodoro ? (onBreak ? "Break" : "Focus \(sessions + 1)") : "Timer" }

    func set(minutes: Int) {
        stop()
        onBreak = false
        total = max(1, minutes) * 60
        remaining = total
    }

    /// Adds or removes time without losing the running state.
    func adjust(by seconds: Int) {
        let wasRunning = running
        if wasRunning { stop() }
        remaining = max(60, remaining + seconds)
        total = max(total + seconds, remaining)
        if wasRunning { start() }
    }

    func toggle() { running ? stop() : start() }

    func start() {
        if remaining <= 0 { remaining = total }
        endDate = Date().addingTimeInterval(Double(remaining))
        withAnimation(Settings.shared.spring) { running = true }
        let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() {
        timer?.invalidate(); timer = nil
        withAnimation(Settings.shared.spring) { running = false }
    }

    func reset() {
        stop()
        if pomodoro { onBreak = false; sessions = 0; total = 25 * 60 }
        remaining = total
    }

    private func tick() {
        remaining = max(0, Int(endDate.timeIntervalSinceNow.rounded()))
        guard remaining == 0 else { return }
        stop()
        NSSound(named: "Glass")?.play()
        guard pomodoro else {
            Activities.shared.show(icon: "timer", seconds: 5, badge: "checkmark.circle.fill", tint: .orange)
            return
        }
        if onBreak {
            onBreak = false
            total = 25 * 60
        } else {
            sessions += 1
            onBreak = true
            total = (sessions % 4 == 0 ? 15 : 5) * 60
        }
        remaining = total
        Activities.shared.show(icon: "timer", seconds: 5,
                               badge: onBreak ? "cup.and.saucer.fill" : "brain.head.profile", tint: onBreak ? .green : .orange)
        start()
    }

    static func format(_ seconds: Int) -> String {
        seconds >= 3600
            ? String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
            : String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}

// MARK: - Notes (several pages)

final class NotesStore: ObservableObject {
    static let shared = NotesStore()
    @Published var pages: [String] { didSet { UserDefaults.standard.set(pages, forKey: "notePages") } }
    @Published var index: Int { didSet { UserDefaults.standard.set(index, forKey: "noteIndex") } }

    private init() {
        let d = UserDefaults.standard
        let saved = d.stringArray(forKey: "notePages") ?? [d.string(forKey: "notes") ?? ""]
        pages = saved.isEmpty ? [""] : saved
        index = min(max(d.integer(forKey: "noteIndex"), 0), max(saved.count - 1, 0))
    }

    var text: String {
        get { pages.indices.contains(index) ? pages[index] : "" }
        set { if pages.indices.contains(index) { pages[index] = newValue } }
    }

    func addPage() { pages.append(""); index = pages.count - 1 }

    func deletePage() {
        guard pages.count > 1 else { pages = [""]; return }
        let removed = index
        index = max(0, removed - 1)
        pages.remove(at: removed)
    }
}

// MARK: - To-dos

struct Todo: Codable, Identifiable, Equatable {
    var id = UUID()
    var text: String
    var done = false
    var starred = false
}

final class TodoStore: ObservableObject {
    static let shared = TodoStore()
    @Published var items: [Todo] = [] {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(items), forKey: "todos") }
    }

    private init() {
        if let data = UserDefaults.standard.data(forKey: "todos"),
           let saved = try? JSONDecoder().decode([Todo].self, from: data) { items = saved }
    }

    var sorted: [Todo] {
        items.sorted { a, b in
            if a.done != b.done { return !a.done }
            if a.starred != b.starred { return a.starred }
            return false
        }
    }

    func update(_ id: UUID, _ change: (inout Todo) -> Void) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        change(&items[i])
    }
}

// MARK: - Mini terminal

final class TerminalSession: ObservableObject {
    static let shared = TerminalSession()
    @Published var output = ""
    @Published var busy = false
    private(set) var cwd = FileManager.default.homeDirectoryForCurrentUser

    var prompt: String { cwd.lastPathComponent + " %" }

    func run(_ raw: String) {
        let cmd = raw.trimmingCharacters(in: .whitespaces)
        guard !cmd.isEmpty, !busy else { return }
        append("\(prompt) \(cmd)\n")
        if cmd == "clear" { output = ""; return }
        if cmd == "cd" || cmd.hasPrefix("cd ") {
            let arg = cmd.dropFirst(2).trimmingCharacters(in: .whitespaces)
            let path = arg.isEmpty ? "~" : arg
            let url = URL(fileURLWithPath: NSString(string: path).expandingTildeInPath, relativeTo: cwd).standardizedFileURL
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue { cwd = url }
            else { append("cd: no such directory: \(arg)\n") }
            return
        }
        busy = true
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-lc", cmd]
        process.currentDirectoryURL = cwd
        process.standardOutput = pipe
        process.standardError = pipe
        process.standardInput = FileHandle.nullDevice
        DispatchQueue.global().async {
            var text: String
            do {
                try process.run()
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                text = String(decoding: data, as: UTF8.self)
            } catch {
                text = "error: \(error.localizedDescription)\n"
            }
            if !text.isEmpty, !text.hasSuffix("\n") { text += "\n" }
            DispatchQueue.main.async {
                self.busy = false
                self.append(text)
            }
        }
    }

    private func append(_ text: String) {
        output += text
        if output.count > 20_000 { output = String(output.suffix(20_000)) }
    }
}
