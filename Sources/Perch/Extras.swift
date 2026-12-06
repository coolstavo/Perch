import AVFoundation
import AppKit
import Network
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Claude Code agents (hooks → local HTTP → notch)

struct AgentRequest: Identifiable {
    let id = UUID()
    let tool: String
    let detail: String
    let project: String
    let session: String
    let connection: NWConnection
}

struct AgentSession: Identifiable, Equatable {
    enum Status: String { case working, waiting, idle }
    let id: String
    var project: String
    var status: Status
    var update: String
    var lastSeen: Date
    /// Icon for what the agent is doing right now.
    var symbol = "ellipsis"
}

final class AgentService: ObservableObject {
    static let shared = AgentService()
    static let port: UInt16 = 47821
    private static let base = "127.0.0.1:\(port)"
    private static let permissionCommand =
        "curl -s --max-time 290 -H 'Expect:' -H 'Content-Type: application/json' -d @- http://\(base)/permission 2>/dev/null || true"
    private static let eventCommand =
        "curl -s --max-time 2 -o /dev/null -H 'Expect:' -H 'Content-Type: application/json' -d @- http://\(base)/event 2>/dev/null || true"
    /// Status events Perch listens to, and whether they take a tool matcher.
    private static let events: [(name: String, matcher: Bool)] = [
        ("SessionStart", false), ("SessionEnd", false), ("UserPromptSubmit", false),
        ("PreToolUse", true), ("PostToolUse", true), ("Stop", false), ("Notification", false),
    ]

    @Published var pending: [AgentRequest] = []
    @Published var sessions: [AgentSession] = []
    @Published var hookInstalled = false
    private var listener: NWListener?

    var workingCount: Int { sessions.filter { $0.status != .idle }.count }
    var waitingCount: Int { sessions.filter { $0.status == .waiting }.count }

    /// Icon for the newest thing any agent is doing (shown in the closed notch).
    var liveSymbol: String {
        let busy = sessions.filter { $0.status != .idle }.sorted { $0.lastSeen > $1.lastSeen }
        guard let latest = busy.first else { return "ellipsis" }
        return latest.status == .waiting ? "hand.raised.fill" : latest.symbol
    }

    private static func symbol(for tool: String) -> String {
        switch tool {
        case "Edit", "Write", "MultiEdit", "NotebookEdit": return "pencil"
        case "Read": return "doc.text"
        case "Bash": return "terminal"
        case "Grep", "Glob": return "magnifyingglass"
        case "WebFetch", "WebSearch": return "globe"
        case "Task", "Agent": return "person.2.fill"
        default: return tool.hasPrefix("mcp__") ? "puzzlepiece.extension" : "gearshape"
        }
    }

    func start() {
        refreshHookState()
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: Self.port)!)
        listener = try? NWListener(using: params)
        listener?.newConnectionHandler = { [weak self] connection in
            connection.start(queue: .main)
            self?.read(connection, Data())
        }
        listener?.start(queue: .main)
        let t = Timer(timeInterval: 30, repeats: true) { [weak self] _ in self?.prune() }
        RunLoop.main.add(t, forMode: .common)
    }

    // MARK: HTTP

    private func read(_ c: NWConnection, _ buffer: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] data, _, done, error in
            guard let self else { return }
            var buf = buffer
            if let data { buf.append(data) }
            if let (path, body) = Self.parse(buf) {
                let json = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any]
                if path.hasPrefix("/debug/demo") {
                    Demo.shared.show(path.components(separatedBy: "tab=").last ?? "off")
                    self.send("{}", on: c)
                } else if path.hasPrefix("/debug/translate") {
                    // Test hook: translate a fixed phrase with the shared translator.
                    MainActor.assumeIsolated {
                        TranslateHost.model.sourceText = "Good morning, how are you today?"
                        TranslateHost.model.translateNow()
                    }
                    self.send("{}", on: c)
                } else if path.hasPrefix("/debug") {
                    let key = NSApp.windows.contains { $0.isKeyWindow }
                    if path.hasPrefix("/debug/error") {
                        let info = MainActor.assumeIsolated {
                            ["error": TranslateHost.model.errorMessage ?? "", "output": TranslateHost.model.translatedText,
                             "engine": TranslateHost.model.engine.rawValue]
                        }
                        let data = try? JSONSerialization.data(withJSONObject: info)
                        self.send(String(decoding: data ?? Data(), as: UTF8.self), on: c)
                        return
                    }
                    self.send("{\"key\":\(key),\"sessions\":\(self.sessions.count),\"working\":\(self.workingCount)}", on: c)
                } else if path.hasPrefix("/permission"), let json, json["tool_name"] is String {
                    self.permission(json, c)
                } else {
                    if let json { self.event(json) }
                    self.send("{}", on: c)
                }
            } else if done || error != nil || buf.count > 4 << 20 {
                c.cancel()
            } else {
                self.read(c, buf)
            }
        }
    }

    private static func parse(_ buf: Data) -> (path: String, body: Data)? {
        guard let split = buf.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        let head = String(decoding: buf[..<split.lowerBound], as: UTF8.self)
        let lines = head.components(separatedBy: "\r\n")
        let path = lines.first?.split(separator: " ").dropFirst().first.map(String.init) ?? "/"
        let length = lines.map { $0.lowercased() }
            .first { $0.hasPrefix("content-length:") }
            .flatMap { Int($0.dropFirst(15).trimmingCharacters(in: .whitespaces)) } ?? 0
        let body = buf[split.upperBound...]
        return body.count >= length ? (path, Data(body.prefix(length))) : nil
    }

    private func send(_ json: String, on c: NWConnection) {
        let response = "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: \(json.utf8.count)\r\nConnection: close\r\n\r\n\(json)"
        c.send(content: Data(response.utf8), completion: .contentProcessed { _ in c.cancel() })
    }

    // MARK: Session tracking

    private func event(_ json: [String: Any]) {
        guard let id = json["session_id"] as? String, let name = json["hook_event_name"] as? String else { return }
        let project = Self.project(json)
        let input = json["tool_input"] as? [String: Any] ?? [:]
        switch name {
        case "SessionEnd":
            withAnimation(Settings.shared.spring) { sessions.removeAll { $0.id == id } }
        case "SessionStart":
            touch(id, project) { _ in }
        case "UserPromptSubmit":
            touch(id, project) { $0.status = .working; $0.update = "Thinking…"; $0.symbol = "ellipsis" }
        case "PreToolUse":
            touch(id, project) {
                $0.status = .working
                $0.update = Self.describe(json["tool_name"] as? String ?? "Tool", input)
                $0.symbol = Self.symbol(for: json["tool_name"] as? String ?? "")
            }
        case "PostToolUse":
            touch(id, project) { if $0.status == .waiting { $0.status = .working } }
        case "Notification":
            let message = json["message"] as? String ?? "Needs attention"
            let kind = json["notification_type"] as? String ?? ""
            // An idle prompt after a finished turn is not work in progress; a permission prompt is.
            let needsYou = kind == "permission_prompt" || message.lowercased().contains("permission")
            touch(id, project) {
                $0.status = needsYou ? .waiting : .idle
                $0.update = message
            }
            if needsYou { Activities.shared.show(icon: "sparkles", seconds: 4, badge: "hand.raised.fill", tint: .purple) }
        case "Stop":
            let wasBusy = sessions.first { $0.id == id }?.status != .idle
            touch(id, project) { $0.status = .idle; $0.update = "Finished" }
            if wasBusy { Activities.shared.show(icon: "sparkles", seconds: 3.5, badge: "checkmark.circle.fill", tint: .green) }
        default:
            break
        }
    }

    private func touch(_ id: String, _ project: String, _ change: (inout AgentSession) -> Void) {
        var session = sessions.first { $0.id == id }
            ?? AgentSession(id: id, project: project, status: .idle, update: "", lastSeen: Date())
        change(&session)
        session.lastSeen = Date()
        if !project.isEmpty { session.project = project }
        withAnimation(Settings.shared.spring) {
            if let i = sessions.firstIndex(where: { $0.id == id }) { sessions[i] = session } else { sessions.append(session) }
        }
    }

    /// Sessions that crashed never send SessionEnd: stop counting them after a long silence.
    private func prune() {
        let now = Date()
        let stale = sessions.filter { now.timeIntervalSince($0.lastSeen) > ($0.status == .idle ? 6 * 3600 : 45 * 60) }
        guard !stale.isEmpty else { return }
        withAnimation(Settings.shared.spring) { sessions.removeAll { s in stale.contains { $0.id == s.id } } }
    }

    private static func project(_ json: [String: Any]) -> String {
        let name = URL(fileURLWithPath: json["cwd"] as? String ?? "").lastPathComponent
        return name.isEmpty || name == "/" ? "Claude" : name
    }

    private static func describe(_ tool: String, _ input: [String: Any]) -> String {
        if let path = input["file_path"] as? String { return "\(tool) \(URL(fileURLWithPath: path).lastPathComponent)" }
        if let command = input["command"] as? String {
            // Claude's own one-line description reads better than the raw command.
            if let summary = input["description"] as? String, !summary.isEmpty { return String(summary.prefix(44)) }
            return String(command.split(separator: "\n").first?.prefix(44) ?? "")
        }
        if let text = (input["description"] ?? input["pattern"] ?? input["query"] ?? input["url"]) as? String {
            return "\(tool): \(text.prefix(36))"
        }
        return tool
    }

    // MARK: Approvals

    private func permission(_ json: [String: Any], _ c: NWConnection) {
        let input = json["tool_input"] as? [String: Any] ?? [:]
        var detail = (input["command"] ?? input["file_path"] ?? input["url"] ?? input["description"]) as? String ?? ""
        if detail.isEmpty, let data = try? JSONSerialization.data(withJSONObject: input) {
            detail = String(decoding: data, as: UTF8.self)
        }
        let session = json["session_id"] as? String ?? ""
        let request = AgentRequest(tool: json["tool_name"] as? String ?? "Tool", detail: String(detail.prefix(400)),
                                   project: Self.project(json), session: session, connection: c)
        withAnimation(Settings.shared.spring) { pending.append(request) }
        if !session.isEmpty {
            touch(session, request.project) { $0.status = .waiting; $0.update = "Wants to use \(request.tool)" }
        }
        NSSound(named: "Tink")?.play()

        // If the client goes away (answered in the terminal, cancelled), drop the request.
        c.receive(minimumIncompleteLength: 1, maximumLength: 1024) { [weak self] _, _, done, error in
            if done || error != nil { self?.remove(request.id) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 280) { [weak self] in self?.respond(request.id, allow: nil) }
    }

    /// allow == nil hands the decision back to Claude Code's own prompt.
    func respond(_ id: UUID, allow: Bool?) {
        guard let request = pending.first(where: { $0.id == id }) else { return }
        var payload: [String: Any] = [:]
        if let allow {
            var decision: [String: Any] = ["behavior": allow ? "allow" : "deny"]
            if !allow { decision["message"] = "Denied from Perch" }
            payload = ["hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": decision]]
        }
        let data = (try? JSONSerialization.data(withJSONObject: payload)) ?? Data("{}".utf8)
        send(String(decoding: data, as: UTF8.self), on: request.connection)
        if allow == true, !request.session.isEmpty {
            touch(request.session, request.project) { $0.status = .working }
        }
        remove(id)
    }

    private func remove(_ id: UUID) {
        withAnimation(Settings.shared.spring) { pending.removeAll { $0.id == id } }
    }

    // MARK: Hook install (only on the user's click in Settings)

    private static var settingsURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/settings.json")
    }

    private func refreshHookState() {
        let text = (try? String(contentsOf: Self.settingsURL, encoding: .utf8)) ?? ""
        hookInstalled = text.contains(Self.base + "/permission")
        // Installed by an older Perch that only knew approvals: add the status events too.
        if hookInstalled, !text.contains(Self.base + "/event") { setHook(installed: true) }
    }

    /// Adds or removes Perch's hooks in ~/.claude/settings.json, leaving every other hook alone.
    /// Returns an error message on failure.
    @discardableResult
    func setHook(installed: Bool) -> String? {
        let url = Self.settingsURL
        var root: [String: Any] = [:]
        if let data = try? Data(contentsOf: url) {
            guard let parsed = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return "settings.json is not valid JSON; left untouched"
            }
            root = parsed
        }
        var hooks = root["hooks"] as? [String: Any] ?? [:]
        func mine(_ entry: [String: Any]) -> Bool {
            guard let data = try? JSONSerialization.data(withJSONObject: entry, options: .withoutEscapingSlashes) else { return false }
            return String(decoding: data, as: UTF8.self).contains(Self.base)
        }
        for key in ["PermissionRequest"] + Self.events.map(\.name) {
            var entries = (hooks[key] as? [[String: Any]] ?? []).filter { !mine($0) }
            if installed {
                var entry: [String: Any]
                if key == "PermissionRequest" {
                    entry = ["hooks": [["type": "command", "command": Self.permissionCommand, "timeout": 300]]]
                } else {
                    entry = ["hooks": [["type": "command", "command": Self.eventCommand, "timeout": 5]]]
                    if Self.events.first(where: { $0.name == key })?.matcher == true { entry["matcher"] = "*" }
                }
                entries.append(entry)
            }
            hooks[key] = entries.isEmpty ? nil : entries
        }
        root["hooks"] = hooks.isEmpty ? nil : hooks
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let backup = url.deletingLastPathComponent().appendingPathComponent("settings.json.perch-backup")
            if let old = try? Data(contentsOf: url), !FileManager.default.fileExists(atPath: backup.path) {
                try old.write(to: backup)
            }
            let data = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
            try data.write(to: url, options: .atomic)
        } catch {
            return error.localizedDescription
        }
        let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        hookInstalled = text.contains(Self.base + "/permission")
        return nil
    }
}

struct AgentsView: View {
    @ObservedObject private var agents = AgentService.shared
    @ObservedObject private var settings = Settings.shared

    var body: some View {
        if agents.pending.isEmpty, agents.sessions.isEmpty {
            VStack(spacing: 6) {
                AgentIcon(size: 30)
                Text(agents.hookInstalled
                     ? "No Claude Code sessions seen yet. Sessions started after the hook was installed show up here."
                     : "Turn on “Claude Code approvals” in Settings to follow and approve agents from the notch.")
                    .font(.system(size: 11))
                    .multilineTextAlignment(.center)
            }
            .foregroundStyle(.white.opacity(0.5))
            .padding(.horizontal, 40)
        } else {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 8) {
                    ForEach(agents.pending) { request in
                        approval(request).transition(.blurFade)
                    }
                    ForEach(agents.sessions.sorted { $0.lastSeen > $1.lastSeen }) { session in
                        row(session).transition(.blurFade)
                    }
                }
            }
        }
    }

    private func approval(_ request: AgentRequest) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: "hand.raised.fill").font(.system(size: 10)).foregroundStyle(.purple)
                Text(request.tool).font(.system(size: 12, weight: .bold))
                Text(request.project).font(.system(size: 10)).foregroundStyle(.white.opacity(0.5))
                Spacer()
                Button("Deny") { agents.respond(request.id, allow: false) }.buttonStyle(Chip(active: false))
                Button("Ask me there") { agents.respond(request.id, allow: nil) }.buttonStyle(Chip(active: false))
                Button("Allow") { agents.respond(request.id, allow: true) }.buttonStyle(Chip(active: true))
            }
            Text(request.detail)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.white.opacity(0.85))
                .lineLimit(4)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.purple.opacity(0.16)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.purple.opacity(0.4)))
    }

    private func row(_ session: AgentSession) -> some View {
        let color: Color = session.status == .working ? settings.accentColor : session.status == .waiting ? .purple : .white.opacity(0.3)
        return HStack(spacing: 9) {
            ZStack {
                Circle().fill(color.opacity(0.18)).frame(width: 24, height: 24)
                if session.status == .working {
                    AgentBuddy(busy: true, color: color).frame(width: 18, height: 14)
                } else {
                    Image(systemName: session.status == .waiting ? "hand.raised.fill" : "checkmark")
                        .font(.system(size: 10, weight: .bold)).foregroundStyle(color)
                }
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(session.project).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                Text(session.update.isEmpty ? session.status.rawValue.capitalized : session.update)
                    .font(.system(size: 10)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
                    .id(session.update).transition(.blurFade)
            }
            Spacer(minLength: 0)
            Text(session.lastSeen, style: .relative)
                .font(.system(size: 9).monospacedDigit()).foregroundStyle(.white.opacity(0.4))
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(0.07)))
    }
}

// MARK: - Lyrics (fetched on demand from lrclib.net)

final class LyricsService: ObservableObject {
    static let shared = LyricsService()

    struct Line { let time: Double; let text: String }

    @Published var lines: [Line] = []
    @Published var plain = ""
    @Published var status = ""
    private var key = ""

    func load(title: String, artist: String, duration: Double) {
        let newKey = title + "\u{1}" + artist
        guard newKey != key, !title.isEmpty else { return }
        key = newKey
        lines = []; plain = ""; status = "Looking for lyrics…"

        var get = URLComponents(string: "https://lrclib.net/api/get")!
        get.queryItems = [.init(name: "track_name", value: title), .init(name: "artist_name", value: artist),
                          .init(name: "duration", value: String(Int(duration)))]
        var search = URLComponents(string: "https://lrclib.net/api/search")!
        search.queryItems = [.init(name: "track_name", value: title), .init(name: "artist_name", value: artist)]

        fetch(get.url!) { [weak self] object in
            if let hit = object as? [String: Any] {
                self?.apply(hit, key: newKey)
            } else {
                self?.fetch(search.url!) { object in
                    self?.apply((object as? [[String: Any]])?.first, key: newKey)
                }
            }
        }
    }

    private func fetch(_ url: URL, _ done: @escaping (Any?) -> Void) {
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.setValue("Perch (personal notch app)", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: request) { data, response, _ in
            let ok = (response as? HTTPURLResponse)?.statusCode == 200
            let object = ok ? data.flatMap { try? JSONSerialization.jsonObject(with: $0) } : nil
            DispatchQueue.main.async { done(object) }
        }.resume()
    }

    private func apply(_ hit: [String: Any]?, key: String) {
        guard key == self.key else { return }
        let synced = hit?["syncedLyrics"] as? String ?? ""
        lines = Self.parse(synced)
        plain = lines.isEmpty ? (hit?["plainLyrics"] as? String ?? "") : ""
        status = lines.isEmpty && plain.isEmpty
            ? ((hit?["instrumental"] as? Bool) == true ? "Instrumental" : "No lyrics found")
            : ""
    }

    private static func parse(_ lrc: String) -> [Line] {
        let pattern = #/^\[(\d+):(\d+(?:\.\d+)?)\]\s*(.*)$/#
        return lrc.split(separator: "\n").compactMap { raw in
            guard let m = try? pattern.wholeMatch(in: raw.trimmingCharacters(in: .whitespaces)),
                  let min = Double(m.1), let sec = Double(m.2) else { return nil }
            return Line(time: min * 60 + sec, text: String(m.3))
        }
    }
}

struct LyricsView: View {
    @ObservedObject private var media = MediaService.shared
    @ObservedObject private var lyrics = LyricsService.shared

    var body: some View {
        Group {
            if !lyrics.lines.isEmpty {
                TimelineView(.periodic(from: .now, by: 0.25)) { _ in
                    let position = media.livePosition
                    let index = lyrics.lines.lastIndex { $0.time <= position }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(index.map { lyrics.lines[$0].text } ?? "♪")
                            .font(.system(size: 12, weight: .semibold))
                            .lineLimit(2)
                        if let next = index.map({ $0 + 1 }) ?? 0 as Int?, next < lyrics.lines.count {
                            Text(lyrics.lines[next].text)
                                .font(.system(size: 10))
                                .foregroundStyle(.white.opacity(0.4))
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                }
            } else if !lyrics.plain.isEmpty {
                ScrollView(showsIndicators: false) {
                    Text(lyrics.plain).font(.system(size: 10)).frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                Text(lyrics.status).font(.system(size: 10)).foregroundStyle(.white.opacity(0.5))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear { reload() }
        .onChange(of: media.title) { reload() }
    }

    private func reload() {
        lyrics.load(title: media.title, artist: media.artist, duration: media.duration)
    }
}

// MARK: - File conversion

enum Converter {
    static func targets(for url: URL) -> [String] {
        let ext = url.pathExtension.lowercased()
        guard let type = UTType(filenameExtension: ext) else { return [] }
        let all: [String]
        if type.conforms(to: .image) { all = ["png", "jpg", "heic", "pdf"] }
        else if type.conforms(to: .movie) { all = ["mp4", "m4a"] }
        else if type.conforms(to: .audio) { all = ["m4a", "wav"] }
        else { all = [] }
        return all.filter { $0 != ext && !($0 == "jpg" && ext == "jpeg") }
    }

    static func convert(_ url: URL, to ext: String) {
        let out = uniqueOutput(for: url, ext: ext)
        Activities.shared.show(icon: "arrow.triangle.2.circlepath", seconds: 30, badge: "ellipsis")
        let finish: (Bool) -> Void = { ok in
            DispatchQueue.main.async {
                if ok { TrayStore.shared.add([out]) }
                Activities.shared.show(icon: "arrow.triangle.2.circlepath", text: ext.uppercased(), seconds: 3,
                                       badge: ok ? "checkmark.circle.fill" : "xmark.circle.fill", tint: ok ? .green : .red)
            }
        }
        switch ext {
        case "png", "jpg", "heic", "pdf":
            run("/usr/bin/sips", ["-s", "format", ext == "jpg" ? "jpeg" : ext, url.path, "--out", out.path], finish)
        case "wav":
            run("/usr/bin/afconvert", ["-f", "WAVE", "-d", "LEI16", url.path, out.path], finish)
        default:
            let preset = ext == "mp4" ? AVAssetExportPresetHighestQuality : AVAssetExportPresetAppleM4A
            guard let session = AVAssetExportSession(asset: AVURLAsset(url: url), presetName: preset) else {
                finish(false)
                return
            }
            session.outputURL = out
            session.outputFileType = ext == "mp4" ? .mp4 : .m4a
            session.exportAsynchronously { finish(session.status == .completed) }
        }
    }

    private static func run(_ tool: String, _ args: [String], _ finish: @escaping (Bool) -> Void) {
        DispatchQueue.global().async {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: tool)
            process.arguments = args
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            do {
                try process.run()
                process.waitUntilExit()
                finish(process.terminationStatus == 0)
            } catch {
                finish(false)
            }
        }
    }

    private static func uniqueOutput(for url: URL, ext: String) -> URL {
        let dir = url.deletingLastPathComponent()
        let base = url.deletingPathExtension().lastPathComponent
        var candidate = dir.appendingPathComponent("\(base).\(ext)")
        var n = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = dir.appendingPathComponent("\(base) \(n).\(ext)")
            n += 1
        }
        return candidate
    }
}

// MARK: - Downloads activity (opt-in; reads the Downloads folder listing)

final class DownloadsService {
    static let shared = DownloadsService()
    private var known: Set<String>?
    private let partial: Set<String> = ["crdownload", "download", "part", "tmp"]

    func start() {
        let t = Timer(timeInterval: 2, repeats: true) { [weak self] _ in self?.poll() }
        RunLoop.main.add(t, forMode: .common)
    }

    private func poll() {
        guard Settings.shared.showDownloads else { known = nil; return }
        let dir = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: dir.path) else { return }
        let finished = Set(names.filter { !$0.hasPrefix(".") && !partial.contains(($0 as NSString).pathExtension.lowercased()) })
        if let known, let new = finished.subtracting(known).first {
            Activities.shared.show(icon: "arrow.down.circle.fill", seconds: 3, badge: "checkmark.circle.fill", tint: .green)
        }
        known = finished
    }
}

// MARK: - Demo mode (for screenshots)

extension Notification.Name {
    static let perchDemo = Notification.Name("perch.demo")
}

/// Fills Perch with made-up content on a plain backdrop, so screenshots show nothing personal.
/// Driven by GET /debug/demo?tab=nook|translate|settings|closed|off on the local port.
final class Demo: ObservableObject {
    static let shared = Demo()
    @Published var active = false
    private var saved: (style: String, widgets: [Widget], target: String, timerWasRunning: Bool)?

    static var backdrop: some View {
        LinearGradient(colors: [Color(red: 0.16, green: 0.13, blue: 0.36), Color(red: 0.55, green: 0.25, blue: 0.48),
                                Color(red: 1.0, green: 0.6, blue: 0.33)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    func show(_ tab: String) {
        if tab == "off" { stop(); return }
        if !active { start() }
        NotificationCenter.default.post(name: .perchDemo, object: tab)
    }

    private func start() {
        let settings = Settings.shared, media = MediaService.shared, timer = TimerService.shared
        let target = MainActor.assumeIsolated { TranslateHost.model.targetCode }
        saved = (settings.style, settings.widgets, target, timer.running)
        active = true
        settings.style = "black"
        settings.widgets = [.media, .timer, .translate]

        media.demo = true
        media.source = "Music"
        media.title = "Golden Hour"
        media.artist = "The Perches"
        media.album = "Songs from the Notch"
        media.duration = 214
        media.position = 73
        media.isPlaying = true
        media.artwork = Self.cover()
        media.tint = Color(red: 1.0, green: 0.72, blue: 0.42)

        if !timer.running { timer.set(minutes: 25); timer.start() }
        AgentService.shared.sessions = [
            AgentSession(id: "demo-1", project: "website", status: .working, update: "Edit Header.tsx", lastSeen: Date(), symbol: "pencil"),
            AgentSession(id: "demo-2", project: "api", status: .working, update: "Run the test suite", lastSeen: Date(), symbol: "terminal"),
        ]
        MainActor.assumeIsolated {
            TranslateHost.model.targetCode = "ja"
            // A fixed result, so the demo needs no network, API key or language download.
            TranslateHost.model.showCanned(source: "Good morning! Shall we get coffee?",
                                           result: "おはようございます！コーヒーを飲みませんか？")
        }
    }

    private func stop() {
        guard active, let saved else { return }
        NotificationCenter.default.post(name: .perchDemo, object: "off")
        let media = MediaService.shared
        media.demo = false
        media.source = nil; media.isPlaying = false; media.artwork = nil; media.tint = .white
        if !saved.timerWasRunning { TimerService.shared.reset() }
        AgentService.shared.sessions.removeAll { $0.id.hasPrefix("demo-") }
        MainActor.assumeIsolated {
            TranslateHost.model.sourceText = ""
            TranslateHost.model.targetCode = saved.target
        }
        Settings.shared.style = saved.style
        Settings.shared.widgets = saved.widgets
        self.saved = nil
        active = false
    }

    /// A made-up album cover: a sun setting behind two hills.
    private static func cover() -> NSImage {
        let size = NSSize(width: 600, height: 600)
        let image = NSImage(size: size)
        image.lockFocus()
        NSGradient(colors: [NSColor(red: 1.0, green: 0.62, blue: 0.3, alpha: 1), NSColor(red: 0.86, green: 0.3, blue: 0.45, alpha: 1),
                            NSColor(red: 0.2, green: 0.14, blue: 0.4, alpha: 1)])?
            .draw(in: NSRect(origin: .zero, size: size), angle: 90)
        NSColor(red: 1, green: 0.9, blue: 0.6, alpha: 1).setFill()
        NSBezierPath(ovalIn: NSRect(x: 200, y: 190, width: 200, height: 200)).fill()
        NSColor(red: 0.24, green: 0.13, blue: 0.36, alpha: 1).setFill()
        NSBezierPath(ovalIn: NSRect(x: -160, y: -330, width: 560, height: 560)).fill()
        NSColor(red: 0.15, green: 0.09, blue: 0.28, alpha: 1).setFill()
        NSBezierPath(ovalIn: NSRect(x: 230, y: -380, width: 620, height: 560)).fill()
        image.unlockFocus()
        return image
    }
}
