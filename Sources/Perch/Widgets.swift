import AVFoundation
import EventKit
import SwiftUI

// MARK: - Media

struct MediaWidget: View {
    @ObservedObject private var media = MediaService.shared
    @ObservedObject private var settings = Settings.shared

    var body: some View {
        GeometryReader { geo in
            let side = max(60, geo.size.height - 20)
            Group {
                if media.source == nil {
                    empty
                } else {
                    HStack(spacing: 14) {
                        cover(side)
                        details
                    }
                    .padding(10)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            // As a background so the oversized blurred art can't stretch the layout.
            .background {
                ZStack { backdrop }
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()
                    .allowsHitTesting(false) // clipping hides the oversized art but it would still swallow clicks
            }
            .contentShape(Rectangle())
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.white.opacity(0.06)))
        }
        .frame(minWidth: 330)
    }

    /// Blurred artwork glow behind the player.
    @ViewBuilder private var backdrop: some View {
        Color.white.opacity(0.07)
        if settings.artBackdrop, let art = media.artwork, media.source != nil {
            Image(nsImage: art)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .scaleEffect(1.6)
                .blur(radius: 42)
                .saturation(1.5)
                .opacity(media.isPlaying ? 0.6 : 0.3)
                .animation(.easeInOut(duration: 0.6), value: media.isPlaying)
                .transition(.opacity)
            Color.black.opacity(0.28)
        }
    }

    private func cover(_ side: CGFloat) -> some View {
        Artwork(image: media.artwork, size: side, radius: 13)
            .id(media.title + media.album)
            .transition(.blurFade)
            .shadow(color: media.tint.opacity(media.isPlaying ? 0.55 : 0), radius: 16, y: 6)
            .shadow(color: .black.opacity(0.45), radius: 8, y: 4)
            .scaleEffect(media.isPlaying ? 1 : 0.88)
            .animation(.spring(response: 0.5, dampingFraction: 0.62), value: media.isPlaying)
            .animation(settings.spring, value: media.title)
            .onTapGesture {
                guard let id = media.bundleID else { return }
                NSRunningApplication.runningApplications(withBundleIdentifier: id).first?.activate()
            }
            .help("Open \(media.source ?? "player")")
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 5) {
                if media.isPlaying { Bars(color: settings.accentColor, count: 4, height: 9) }
                Text((media.source ?? "").uppercased())
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.white.opacity(0.5))
                Spacer(minLength: 0)
                Button { withAnimation(settings.spring) { settings.showLyrics.toggle() } } label: {
                    Image(systemName: "quote.bubble" + (settings.showLyrics ? ".fill" : ""))
                        .font(.system(size: 11))
                        .foregroundStyle(settings.showLyrics ? settings.accentColor : .white.opacity(0.5))
                }
                .buttonStyle(Press())
                .help("Lyrics (looked up on lrclib.net)")
            }
            Spacer(minLength: 4)
            VStack(alignment: .leading, spacing: 2) {
                Text(media.title).font(.system(size: 15, weight: .bold)).lineLimit(1)
                Text(media.artist).font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
                if !media.album.isEmpty, !settings.showLyrics {
                    Text(media.album).font(.system(size: 10)).foregroundStyle(.white.opacity(0.45)).lineLimit(1)
                }
            }
            .id(media.title + media.artist)
            .transition(.blurFade)
            .animation(settings.spring, value: media.title)
            if settings.showLyrics {
                LyricsView().padding(.top, 5).transition(.blurFade)
            }
            Spacer(minLength: 4)
            Scrubber()
            HStack(spacing: 0) {
                Spacer()
                control("backward.fill", action: media.previous)
                Spacer()
                control(media.isPlaying ? "pause.fill" : "play.fill", size: 22, action: media.playPause)
                Spacer()
                control("forward.fill", action: media.next)
                Spacer()
            }
            .padding(.top, 2)
        }
    }

    private var empty: some View {
        VStack(spacing: 8) {
            Image(systemName: "music.note.list").font(.system(size: 26)).foregroundStyle(.white.opacity(0.5))
            Text(media.denied ? "Allow Perch under System Settings › Privacy & Security › Automation"
                              : "Nothing playing")
                .font(.system(size: 11)).foregroundStyle(.white.opacity(0.55)).multilineTextAlignment(.center)
            HStack(spacing: 6) {
                ForEach(["/Applications/Spotify.app", "/System/Applications/Music.app"], id: \.self) { path in
                    if FileManager.default.fileExists(atPath: path) {
                        Button("Open " + URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent) {
                            NSWorkspace.shared.open(URL(fileURLWithPath: path))
                        }
                        .buttonStyle(Chip(active: false))
                    }
                }
            }
        }
        .padding(10)
    }

    private func control(_ icon: String, size: CGFloat = 15, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: size))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 34, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(Press())
    }
}

/// Progress bar that fattens under the pointer and can be dragged to seek.
struct Scrubber: View {
    @ObservedObject private var media = MediaService.shared
    @ObservedObject private var settings = Settings.shared
    @State private var drag: Double?
    @State private var hover = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.2)) { _ in
            let position = drag ?? media.livePosition
            let fraction = media.duration > 0 ? min(max(position / media.duration, 0), 1) : 0
            VStack(spacing: 2) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.2))
                        Capsule().fill(settings.accentColor).frame(width: geo.size.width * fraction)
                    }
                    .frame(height: hover || drag != nil ? 8 : 4)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            drag = min(max(value.location.x / geo.size.width, 0), 1) * media.duration
                        }
                        .onEnded { _ in
                            if let d = drag { media.seek(d) }
                            drag = nil
                        })
                }
                .frame(height: 12)
                HStack {
                    Text(TimerService.format(Int(position)))
                    Spacer()
                    Text("-" + TimerService.format(max(0, Int(media.duration - position))))
                }
                .font(.system(size: 9, weight: .medium).monospacedDigit())
                .foregroundStyle(.white.opacity(hover || drag != nil ? 0.8 : 0.45))
            }
            .animation(.linear(duration: 0.2), value: fraction)
        }
        .onHover { h in withAnimation(.spring(response: 0.25, dampingFraction: 0.7)) { hover = h } }
    }
}

// MARK: - Calendar

struct CalendarWidget: View {
    @ObservedObject private var calendar = CalendarService.shared
    @ObservedObject private var settings = Settings.shared
    private let cal = Calendar.current

    var body: some View {
        Card(title: nil) {
            HStack(alignment: .center, spacing: 7) {
                Text(calendar.day.formatted(.dateTime.day()))
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .contentTransition(.numericText())
                VStack(alignment: .leading, spacing: 0) {
                    Text(calendar.day.formatted(.dateTime.weekday(.wide)).uppercased())
                        .font(.system(size: 9, weight: .bold)).foregroundStyle(settings.accentColor)
                    Text(calendar.day.formatted(.dateTime.month(.wide)))
                        .font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.6))
                }
                Spacer(minLength: 0)
                Button { NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Calendar.app")) } label: {
                    Image(systemName: "arrow.up.right").font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white.opacity(0.5))
                }
                .buttonStyle(Press())
                .help("Open Calendar")
            }
            weekStrip
            if !calendar.authorized {
                Spacer(minLength: 0)
                Button("Allow calendar access") { calendar.requestAccess() }
                    .buttonStyle(Chip(active: true)).frame(maxWidth: .infinity)
                Spacer(minLength: 0)
            } else if calendar.events.isEmpty {
                Spacer(minLength: 0)
                Label(cal.isDateInToday(calendar.day) ? "Nothing else today" : "Nothing planned", systemImage: "checkmark.circle")
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
                    .frame(maxWidth: .infinity)
                Spacer(minLength: 0)
            } else {
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(Array(calendar.events.enumerated()), id: \.offset) { index, event in
                            row(event, first: index == 0)
                        }
                    }
                }
                .transition(.blurFade)
                .id(calendar.day)
            }
        }
        .frame(minWidth: 170)
        .onAppear { calendar.start(); calendar.reload() }
    }

    private var weekStrip: some View {
        HStack(spacing: 2) {
            ForEach(0..<7, id: \.self) { offset in
                let date = cal.date(byAdding: .day, value: offset, to: cal.startOfDay(for: Date()))!
                let selected = cal.isDate(date, inSameDayAs: calendar.day)
                Button { withAnimation(settings.spring) { calendar.select(date) } } label: {
                    VStack(spacing: 1) {
                        Text(date.formatted(.dateTime.weekday(.narrow)))
                            .font(.system(size: 8, weight: .semibold)).opacity(0.6)
                        Text(date.formatted(.dateTime.day()))
                            .font(.system(size: 10, weight: selected ? .bold : .medium))
                    }
                    .foregroundStyle(selected ? .black : .white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 3)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(selected ? settings.accentColor : .white.opacity(0.06)))
                }
                .buttonStyle(Press())
            }
        }
    }

    private func row(_ event: EKEvent, first: Bool) -> some View {
        let now = Date()
        let live = event.startDate <= now && !event.isAllDay
        return HStack(spacing: 6) {
            Capsule().fill(Color(nsColor: event.calendar.color)).frame(width: 3)
            VStack(alignment: .leading, spacing: 1) {
                Text(event.title ?? "Event").font(.system(size: 11, weight: .semibold)).lineLimit(1)
                Text(time(event) + ((event.location ?? "").isEmpty ? "" : " · " + event.location!))
                    .font(.system(size: 9)).foregroundStyle(.white.opacity(0.5)).lineLimit(1)
            }
            Spacer(minLength: 0)
            if live {
                Text("NOW").font(.system(size: 8, weight: .heavy)).foregroundStyle(settings.accentColor)
            } else if first, cal.isDateInToday(event.startDate), !event.isAllDay {
                Text(relative(event.startDate)).font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.7))
            }
        }
        .padding(.vertical, 3).padding(.horizontal, 5)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(.white.opacity(live ? 0.1 : 0.04)))
        .fixedSize(horizontal: false, vertical: true)
    }

    private func time(_ e: EKEvent) -> String {
        if e.isAllDay { return "All day" }
        return e.startDate.formatted(date: .omitted, time: .shortened) + " – "
            + e.endDate.formatted(date: .omitted, time: .shortened)
    }

    private func relative(_ date: Date) -> String {
        let minutes = max(1, Int(date.timeIntervalSinceNow / 60))
        return minutes < 60 ? "in \(minutes)m" : "in \(minutes / 60)h \(minutes % 60)m"
    }
}

// MARK: - To-do

struct TodoWidget: View {
    @ObservedObject private var store = TodoStore.shared
    @ObservedObject private var settings = Settings.shared
    @State private var draft = ""

    var body: some View {
        let done = store.items.filter(\.done).count
        Card(title: nil) {
            HStack(spacing: 6) {
                Text("TO-DO").font(.system(size: 9, weight: .bold)).foregroundStyle(.white.opacity(0.4))
                Spacer(minLength: 0)
                if !store.items.isEmpty {
                    Text("\(done)/\(store.items.count)")
                        .font(.system(size: 9, weight: .bold).monospacedDigit())
                        .foregroundStyle(done == store.items.count ? settings.accentColor : .white.opacity(0.6))
                        .contentTransition(.numericText())
                }
                if done > 0 {
                    Button { withAnimation(settings.spring) { store.items.removeAll(where: \.done) } } label: {
                        Image(systemName: "archivebox").font(.system(size: 9, weight: .bold)).foregroundStyle(.white.opacity(0.5))
                    }
                    .buttonStyle(Press())
                    .help("Clear completed")
                }
            }
            if !store.items.isEmpty {
                ProgressBar(value: Double(done) / Double(store.items.count), color: settings.accentColor).frame(height: 3)
            }
            HStack(spacing: 5) {
                Image(systemName: "plus").font(.system(size: 9, weight: .bold)).foregroundStyle(.white.opacity(0.4))
                TextField("Add a task", text: $draft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11))
                    .onSubmit {
                        let text = draft.trimmingCharacters(in: .whitespaces)
                        if !text.isEmpty { withAnimation(settings.spring) { store.items.insert(Todo(text: text), at: 0) } }
                        draft = ""
                    }
            }
            .padding(.horizontal, 7).padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(.white.opacity(0.08)))
            if store.items.isEmpty {
                Spacer(minLength: 0)
                Text("All clear").font(.system(size: 11)).foregroundStyle(.white.opacity(0.4)).frame(maxWidth: .infinity)
                Spacer(minLength: 0)
            } else {
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(store.sorted) { item in
                            TodoRow(item: item).transition(.blurFade)
                        }
                    }
                    .animation(settings.spring, value: store.items)
                }
            }
        }
        .frame(minWidth: 170)
    }
}

struct TodoRow: View {
    let item: Todo
    @ObservedObject private var store = TodoStore.shared
    @ObservedObject private var settings = Settings.shared
    @State private var hover = false

    var body: some View {
        HStack(spacing: 6) {
            Button { withAnimation(settings.spring) { store.update(item.id) { $0.done.toggle() } } } label: {
                Image(systemName: item.done ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 13))
                    .foregroundStyle(item.done ? settings.accentColor : .white.opacity(0.55))
                    .contentTransition(.symbolEffect(.replace))
            }
            Text(item.text)
                .font(.system(size: 11))
                .strikethrough(item.done)
                .foregroundStyle(.white.opacity(item.done ? 0.4 : 1))
                .lineLimit(1)
            Spacer(minLength: 0)
            if hover {
                Button { withAnimation(settings.spring) { store.items.removeAll { $0.id == item.id } } } label: {
                    Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).foregroundStyle(.white.opacity(0.5))
                }
                .transition(.opacity)
            }
            if hover || item.starred {
                Button { withAnimation(settings.spring) { store.update(item.id) { $0.starred.toggle() } } } label: {
                    Image(systemName: item.starred ? "star.fill" : "star")
                        .font(.system(size: 9))
                        .foregroundStyle(item.starred ? .yellow : .white.opacity(0.4))
                }
            }
        }
        .buttonStyle(Press())
        .padding(.vertical, 3).padding(.horizontal, 4)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(.white.opacity(hover ? 0.07 : 0)))
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
    }
}

// MARK: - Timer

struct TimerWidget: View {
    @ObservedObject private var timer = TimerService.shared
    @ObservedObject private var settings = Settings.shared

    var body: some View {
        let color: Color = timer.onBreak ? .green : settings.accentColor
        Card(title: nil) {
            HStack {
                Text(timer.label.uppercased()).font(.system(size: 9, weight: .bold)).foregroundStyle(.white.opacity(0.4))
                Spacer(minLength: 0)
                Button { withAnimation(settings.spring) { timer.pomodoro.toggle(); timer.set(minutes: 25) } } label: {
                    Label("Pomodoro", systemImage: "brain.head.profile")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(timer.pomodoro ? color : .white.opacity(0.45))
                }
                .buttonStyle(Press())
                .help("Cycle 25-minute focus sessions with breaks")
            }
            ZStack {
                Circle().stroke(.white.opacity(0.1), lineWidth: 6)
                Circle().trim(from: 0, to: max(0.001, timer.progress))
                    .stroke(color, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .shadow(color: color.opacity(timer.running ? 0.6 : 0), radius: 6)
                    .animation(.linear(duration: 0.5), value: timer.progress)
                Text(TimerService.format(timer.remaining))
                    .font(.system(size: 20, weight: .semibold, design: .rounded).monospacedDigit())
                    .contentTransition(.numericText())
                    .animation(.spring(response: 0.3, dampingFraction: 0.8), value: timer.remaining)
                    .minimumScaleFactor(0.6)
                    .padding(.horizontal, 12)
            }
            .aspectRatio(1, contentMode: .fit)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.vertical, 2)
            HStack(spacing: 4) {
                if timer.pomodoro {
                    ForEach(0..<4, id: \.self) { i in
                        Circle().fill(i < timer.sessions % 4 || (timer.sessions > 0 && timer.sessions % 4 == 0 && timer.onBreak)
                                      ? color : .white.opacity(0.15))
                            .frame(width: 6, height: 6)
                    }
                } else {
                    ForEach([5, 15, 25, 50], id: \.self) { m in
                        Button("\(m)") { withAnimation(settings.spring) { timer.set(minutes: m) } }
                            .buttonStyle(Chip(active: timer.total == m * 60))
                    }
                }
            }
            .frame(maxWidth: .infinity)
            HStack(spacing: 10) {
                icon("minus") { timer.adjust(by: -60) }
                icon("arrow.counterclockwise") { timer.reset() }
                Button { timer.toggle() } label: {
                    Image(systemName: timer.running ? "pause.fill" : "play.fill")
                        .font(.system(size: 12, weight: .bold))
                        .contentTransition(.symbolEffect(.replace))
                        .foregroundStyle(.black)
                        .frame(width: 30, height: 24)
                        .background(Capsule().fill(color))
                }
                .buttonStyle(Press())
                icon("plus") { timer.adjust(by: 60) }
            }
            .frame(maxWidth: .infinity)
        }
        .frame(minWidth: 170)
    }

    private func icon(_ name: String, action: @escaping () -> Void) -> some View {
        Button { withAnimation(settings.spring) { action() } } label: {
            Image(systemName: name).font(.system(size: 10, weight: .bold))
                .frame(width: 24, height: 24)
                .background(Circle().fill(.white.opacity(0.1)))
        }
        .buttonStyle(Press())
    }
}

struct Chip: ButtonStyle {
    var active: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 10, weight: .semibold))
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(Capsule().fill(.white.opacity(active ? 0.22 : 0.08)))
            .background {
                // Buttons pick up the notch tint too.
                if let tint = Settings.shared.tintColor { Capsule().fill(tint.opacity(active ? 0.3 : 0.12)) }
            }
            .opacity(configuration.isPressed ? 0.7 : 1)
            .scaleEffect(configuration.isPressed ? 0.9 : 1)
            .animation(.spring(response: 0.24, dampingFraction: 0.55), value: configuration.isPressed)
    }
}

// MARK: - Notes

struct NotesWidget: View {
    @ObservedObject private var notes = NotesStore.shared
    @ObservedObject private var settings = Settings.shared
    @State private var copied = false

    var body: some View {
        Card(title: nil) {
            HStack(spacing: 4) {
                Text("NOTES").font(.system(size: 9, weight: .bold)).foregroundStyle(.white.opacity(0.4))
                Spacer(minLength: 0)
                ForEach(notes.pages.indices, id: \.self) { i in
                    Button { withAnimation(settings.spring) { notes.index = i } } label: {
                        Text("\(i + 1)")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(i == notes.index ? .black : .white.opacity(0.6))
                            .frame(width: 16, height: 16)
                            .background(Circle().fill(i == notes.index ? settings.accentColor : .white.opacity(0.1)))
                    }
                }
                if notes.pages.count < 6 {
                    Button { withAnimation(settings.spring) { notes.addPage() } } label: {
                        Image(systemName: "plus").font(.system(size: 8, weight: .bold)).frame(width: 16, height: 16)
                            .background(Circle().fill(.white.opacity(0.1)))
                    }
                }
            }
            .buttonStyle(Press())
            TextEditor(text: Binding(get: { notes.text }, set: { notes.text = $0 }))
                .font(.system(size: 11))
                .scrollContentBackground(.hidden)
                .scrollIndicators(.never)
                .id(notes.index)
                .transition(.blurFade)
                .overlay(alignment: .topLeading) {
                    if notes.text.isEmpty {
                        Text("Jot something down…").font(.system(size: 11)).foregroundStyle(.white.opacity(0.3))
                            .padding(.leading, 5).allowsHitTesting(false)
                    }
                }
            HStack(spacing: 8) {
                Text("\(notes.text.split { $0.isWhitespace || $0.isNewline }.count) words")
                    .font(.system(size: 9)).foregroundStyle(.white.opacity(0.4))
                Spacer(minLength: 0)
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(notes.text, forType: .string)
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { copied = false }
                } label: {
                    Image(systemName: copied ? "checkmark" : "doc.on.doc").contentTransition(.symbolEffect(.replace))
                }
                .help("Copy this page")
                Button { withAnimation(settings.spring) { notes.deletePage() } } label: { Image(systemName: "trash") }
                    .help("Delete this page")
            }
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(.white.opacity(0.5))
            .buttonStyle(Press())
        }
        .frame(minWidth: 170)
    }
}

// MARK: - Mirror

final class Camera: NSObject, ObservableObject, AVCapturePhotoCaptureDelegate {
    static let shared = Camera()
    let session = AVCaptureSession()
    @Published var denied = false
    private let output = AVCapturePhotoOutput()
    private let queue = DispatchQueue(label: "perch.camera")
    private var configured = false

    func start() {
        AVCaptureDevice.requestAccess(for: .video) { granted in
            guard granted else {
                DispatchQueue.main.async { self.denied = true }
                return
            }
            self.queue.async {
                if !self.configured,
                   let device = AVCaptureDevice.default(for: .video),
                   let input = try? AVCaptureDeviceInput(device: device) {
                    self.session.beginConfiguration()
                    if self.session.canAddInput(input) { self.session.addInput(input) }
                    if self.session.canAddOutput(self.output) { self.session.addOutput(self.output) }
                    self.session.commitConfiguration()
                    self.configured = true
                }
                self.session.startRunning()
            }
        }
    }

    func stop() { queue.async { self.session.stopRunning() } }

    func snap() {
        queue.async {
            guard self.session.isRunning else { return }
            self.output.capturePhoto(with: AVCapturePhotoSettings(), delegate: self)
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        guard let data = photo.fileDataRepresentation() else { return }
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Perch/Snapshots")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let stamp = Date().formatted(.iso8601.dateSeparator(.dash).timeSeparator(.omitted))
        let url = dir.appendingPathComponent("Mirror \(stamp).jpg")
        guard (try? data.write(to: url)) != nil else { return }
        DispatchQueue.main.async {
            TrayStore.shared.add([url])
            Activities.shared.show(icon: "camera.fill", seconds: 2.5, badge: "tray.and.arrow.down.fill")
        }
    }
}

struct MirrorWidget: View {
    @ObservedObject private var camera = Camera.shared
    @ObservedObject private var settings = Settings.shared
    @AppStorage("mirrorFlip") private var flipped = true
    @State private var on = false
    @State private var hover = false
    @State private var flash = false

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.white.opacity(0.07))
            if on {
                CameraPreview(session: camera.session, mirrored: flipped)
                    .transition(.blurFade)
                Color.white.opacity(flash ? 0.8 : 0).allowsHitTesting(false)
                if hover {
                    HStack(spacing: 8) {
                        control("arrow.left.and.right.righttriangle.left.righttriangle.right") { flipped.toggle() }
                        control("camera.fill") {
                            camera.snap()
                            flash = true
                            withAnimation(.easeOut(duration: 0.4)) { flash = false }
                        }
                        control("video.slash.fill") { setOn(false) }
                    }
                    .padding(6)
                    .background(Capsule().fill(.black.opacity(0.55)))
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, 8)
                    .transition(.blurFade)
                }
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "person.crop.square").font(.system(size: 26))
                    Text(camera.denied ? "Camera access is off in System Settings" : "Tap for mirror")
                        .font(.system(size: 10)).multilineTextAlignment(.center)
                }
                .foregroundStyle(.white.opacity(0.5))
                .padding(8)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .frame(minWidth: 170, maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture { if !on { setOn(true) } }
        .onHover { h in withAnimation(.easeOut(duration: 0.2)) { hover = h } }
        .onDisappear { if on { camera.stop(); on = false } }
    }

    private func setOn(_ value: Bool) {
        withAnimation(settings.spring) { on = value }
        value ? camera.start() : camera.stop()
    }

    private func control(_ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 10, weight: .bold)).frame(width: 22, height: 20)
        }
        .buttonStyle(Press())
    }
}

struct CameraPreview: NSViewRepresentable {
    let session: AVCaptureSession
    var mirrored: Bool

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        view.layer = layer
        view.wantsLayer = true
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        guard let connection = (view.layer as? AVCaptureVideoPreviewLayer)?.connection,
              connection.isVideoMirroringSupported else { return }
        connection.automaticallyAdjustsVideoMirroring = false
        connection.isVideoMirrored = mirrored
    }
}
