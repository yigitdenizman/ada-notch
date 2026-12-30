import AppKit
import SwiftUI

/// Çalan her şeyi izler: YouTube Music, tarayıcıdaki video, Spotify, Apple Music...
/// Aynı anda birden fazlası çalabilir; ada bunlardan birini (`shown`) gösterir ve yalnızca ona komut gönderir.
/// Bilgi Resources/now-playing.js yardımcısından satır satır gelir.
final class MusicController: ObservableObject {
    struct Track: Equatable {
        var title: String
        var artist: String
        var duration: TimeInterval
    }

    struct Source: Identifiable {
        let id: String   // uygulamanın kimliği
        var name: String
        var track: Track
        var isPlaying = false
        var artwork: NSImage?
        var tint: Color = .white
        fileprivate var canNext = true
        fileprivate var canPrevious = true
        fileprivate var canSeek = false
        fileprivate var position: TimeInterval = 0
        fileprivate var positionDate = Date()
        fileprivate var reportedPlaying = false
        fileprivate var reportedPosition: TimeInterval = 0
        fileprivate var reportedDate = Date()
        fileprivate var seeked = Date.distantPast
        /// Çalmaya başladığı veya durduğu an.
        fileprivate var changed = Date()

        fileprivate func elapsed(at date: Date) -> TimeInterval {
            isPlaying ? position + date.timeIntervalSince(positionDate) : position
        }
    }

    /// Yardımcının gönderdiği bir satır. Başlık yoksa o uygulamada çalan bir şey kalmamıştır.
    private struct Update: Decodable {
        var app: String
        var name: String?
        var title: String?
        var artist: String?
        var duration: TimeInterval?
        var elapsed: TimeInterval?
        var timestamp: TimeInterval?
        var playing: Bool?
        var next: Bool?
        var previous: Bool?
        var seek: Bool?
        var artwork: String?
    }

    private enum Command: Int { case toggle = 2, next = 4, previous = 5, seek = 24 }

    /// İleri ve geri düğmelerinin yaptığı iş. Tek bir video gibi "sonraki"si olmayan kaynaklarda 10 saniye atlanır.
    enum Step { case track, seconds, unavailable }

    @Published private(set) var sources: [Source] = []
    @Published private(set) var shownID: String?
    /// Ada açıkken gösterilen kaynak kendiliğinden değişmez.
    var holdsSelection = false { didSet { if !holdsSelection { chooseSource() } } }

    var shown: Source? { sources.first { $0.id == shownID } }
    var track: Track? { shown?.track }
    var isPlaying: Bool { shown?.isPlaying ?? false }
    var tint: Color { shown?.tint ?? .white }

    private var recheck: DispatchWorkItem?
    private var helper: Process?
    private var buffer = Data()
    private let commandQueue = DispatchQueue(label: "ada.commands")

    func start() {
        guard let script = Bundle.main.path(forResource: "now-playing", ofType: "js") else { return }
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-l", "JavaScript", script]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil; return }
            DispatchQueue.main.async { self?.receive(data) }
        }
        process.terminationHandler = { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
                guard let self, self.helper != nil else { return }
                self.buffer.removeAll()
                self.sources.removeAll()
                self.start()
            }
        }
        helper = process
        try? process.run()
    }

    func stop() {
        let process = helper
        helper = nil
        if process?.isRunning == true { process?.terminate() }
    }

    func progress(at date: Date) -> Double {
        guard let shown, shown.track.duration > 0 else { return 0 }
        return min(max(0, shown.elapsed(at: date) / shown.track.duration), 1)
    }

    // MARK: Kaynak seçimi

    func select(_ id: String) {
        if sources.contains(where: { $0.id == id }) { shownID = id }
    }

    func selectNext() {
        guard sources.count > 1, let index = sources.firstIndex(where: { $0.id == shownID }) else { return }
        shownID = sources[(index + 1) % sources.count].id
    }

    /// Gösterilen kaynak çaldığı sürece kalır. Durduysa ve başka biri çalıyorsa ona geçilir.
    private func chooseSource() {
        recheck?.cancel()
        let playing = sources.filter(\.isPlaying).max { $0.changed < $1.changed }
        guard let shown else {
            shownID = (playing ?? sources.last)?.id
            return
        }
        guard !shown.isPlaying, !holdsSelection, let playing else { return }
        // İki şarkı arasındaki kısa duraklamada diğerine atlama.
        let wait = 2.5 - Date().timeIntervalSince(shown.changed)
        if wait <= 0 {
            shownID = playing.id
        } else {
            let work = DispatchWorkItem { [weak self] in self?.chooseSource() }
            recheck = work
            DispatchQueue.main.asyncAfter(deadline: .now() + wait + 0.05, execute: work)
        }
    }

    // MARK: Kontroller

    func togglePlay() {
        guard let index = sources.firstIndex(where: { $0.id == shownID }) else { return }
        // Düğme hemen tepki versin; oynatıcı uymazsa gerçek duruma geri dön.
        let id = sources[index].id
        sources[index].position = sources[index].elapsed(at: Date())
        sources[index].positionDate = Date()
        sources[index].isPlaying.toggle()
        sources[index].changed = Date()
        send(.toggle)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self, let index = self.sources.firstIndex(where: { $0.id == id }),
                  self.sources[index].isPlaying != self.sources[index].reportedPlaying else { return }
            self.sources[index].isPlaying = self.sources[index].reportedPlaying
            self.chooseSource()
        }
    }

    var nextStep: Step { step(track: shown?.canNext) }
    var previousStep: Step { step(track: shown?.canPrevious) }

    private func step(track: Bool?) -> Step {
        guard let shown, let track else { return .unavailable }
        return track ? .track : shown.canSeek && shown.track.duration > 0 ? .seconds : .unavailable
    }

    func next() {
        switch nextStep {
        case .track: send(.next)
        case .seconds: seek(by: 10)
        case .unavailable: break
        }
    }

    func previous() {
        switch previousStep {
        case .track: send(.previous)
        case .seconds: seek(by: -10)
        case .unavailable: break
        }
    }

    private func seek(by seconds: TimeInterval) {
        guard let index = sources.firstIndex(where: { $0.id == shownID }) else { return }
        // Çubuk hemen ilerlesin ki üst üste basışlar toplansın; sonra oynatıcının bildirdiği konuma dön.
        let now = Date(), id = sources[index].id
        let target = min(max(0, sources[index].elapsed(at: now) + seconds), sources[index].track.duration)
        sources[index].position = target
        sources[index].positionDate = now
        sources[index].seeked = now
        send(.seek, position: target)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            guard let self, let index = self.sources.firstIndex(where: { $0.id == id }), self.sources[index].seeked == now else { return }
            self.sources[index].position = self.sources[index].reportedPosition
            self.sources[index].positionDate = self.sources[index].reportedDate
        }
    }

    private func send(_ command: Command, position: TimeInterval? = nil) {
        guard let shown, let script = Bundle.main.path(forResource: "send-command", ofType: "js") else { return }
        #if DEBUG
        guard shown.id.hasPrefix("local.ada.") else { return }   // testler gerçek müziğe dokunmasın
        #endif
        let id = shown.id
        commandQueue.async {   // sırayla: üst üste basışlar birbirinin hedefini değiştirmesin
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-l", "JavaScript", script, id, String(command.rawValue)] + (position.map { [String($0)] } ?? [])
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            guard (try? process.run()) != nil else { return }
            process.waitUntilExit()
        }
    }

    // MARK: Yardımcıdan gelenler

    private func receive(_ data: Data) {
        buffer.append(data)
        while let end = buffer.firstIndex(of: UInt8(ascii: "\n")) {
            let line = buffer[buffer.startIndex..<end]
            if let update = try? JSONDecoder().decode(Update.self, from: line) { apply(update) }
            buffer.removeSubrange(buffer.startIndex...end)
        }
    }

    private func apply(_ update: Update) {
        #if DEBUG
        if let only = ProcessInfo.processInfo.environment["ADA_ONLY"], !update.app.hasPrefix(only) { return }
        #endif
        defer { chooseSource() }
        guard let title = update.title else {
            sources.removeAll { $0.id == update.app }
            return
        }
        let track = Track(title: title, artist: update.artist ?? "", duration: update.duration ?? 0)
        let index = sources.firstIndex { $0.id == update.app }
        var source = index.map { sources[$0] } ?? Source(id: update.app, name: update.name ?? "", track: track)
        let playing = update.playing ?? false
        if source.isPlaying != playing { source.changed = Date() }
        source.track = track
        source.isPlaying = playing
        source.reportedPlaying = playing
        source.canNext = update.next ?? true
        source.canPrevious = update.previous ?? true
        source.canSeek = update.seek ?? false
        source.reportedPosition = update.elapsed ?? 0
        source.reportedDate = update.timestamp.map { $0 > 0 ? Date(timeIntervalSince1970: $0) : Date() } ?? Date()
        if Date().timeIntervalSince(source.seeked) > 2 {
            source.position = source.reportedPosition
            source.positionDate = source.reportedDate
        }
        if let base64 = update.artwork {
            source.artwork = Data(base64Encoded: base64).flatMap(NSImage.init(data:))
            source.tint = source.artwork?.vividAverage ?? .white
        }
        if let index { sources[index] = source } else { sources.append(source) }
    }

    #if DEBUG
    func fake(_ id: String, title: String, artist: String, name: String, playing: Bool, artwork: NSImage) {
        var source = Source(id: id, name: name, track: Track(title: title, artist: artist, duration: 214))
        source.position = 73
        source.isPlaying = playing
        source.reportedPlaying = playing
        source.artwork = artwork
        source.tint = artwork.vividAverage ?? .white
        sources.append(source)
        chooseSource()
    }
    #endif
}

private extension NSImage {
    /// Kapağın ortalama rengi; siyah üstünde okunacak kadar açılmış hâli.
    var vividAverage: Color? {
        guard let cg = cgImage(forProposedRect: nil, context: nil, hints: nil),
              let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .medium
        context.draw(cg, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        guard let p = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        let color = NSColor(srgbRed: CGFloat(p[0]) / 255, green: CGFloat(p[1]) / 255, blue: CGFloat(p[2]) / 255, alpha: 1)
        return Color(hue: color.hueComponent,
                     saturation: min(color.saturationComponent * 1.3, 0.75),
                     brightness: max(color.brightnessComponent, 0.85))
    }
}
