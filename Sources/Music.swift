import AppKit
import SwiftUI

/// O an çalan şarkıyı izler: YouTube Music, Spotify, Apple Music ve macOS'a bilgi veren her oynatıcı.
/// Bilgi Resources/now-playing.js yardımcısından satır satır gelir.
final class MusicController: ObservableObject {
    struct Track: Equatable {
        var title: String
        var artist: String
        var duration: TimeInterval
    }

    /// Yardımcının gönderdiği bir satır. Boş nesne "çalan bir şey yok" demektir.
    private struct Update: Decodable {
        var app: String?
        var title: String?
        var artist: String?
        var duration: TimeInterval?
        var elapsed: TimeInterval?
        var timestamp: TimeInterval?
        var playing: Bool?
        var artwork: String?
    }

    private enum Command: Int { case toggle = 2, next = 4, previous = 5 }

    @Published private(set) var track: Track?
    @Published private(set) var isPlaying = false
    @Published private(set) var artwork: NSImage?
    @Published private(set) var tint: Color = .white

    /// Çalan uygulamanın kimliği; düğmeler yalnızca ona komut gönderir.
    private var app = ""
    private var position: TimeInterval = 0
    private var positionDate = Date()
    private var reportedPlaying = false
    private var helper: Process?
    private var buffer = Data()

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
        guard let track, track.duration > 0 else { return 0 }
        return min(max(0, elapsed(at: date) / track.duration), 1)
    }

    private func elapsed(at date: Date) -> TimeInterval {
        isPlaying ? position + date.timeIntervalSince(positionDate) : position
    }

    // MARK: Kontroller

    func togglePlay() {
        // Düğme hemen tepki versin; oynatıcı uymazsa gerçek duruma geri dön.
        position = elapsed(at: Date())
        positionDate = Date()
        isPlaying.toggle()
        send(.toggle)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self, self.isPlaying != self.reportedPlaying else { return }
            self.isPlaying = self.reportedPlaying
        }
    }
    func next() { send(.next) }
    func previous() { send(.previous) }

    private func send(_ command: Command) {
        guard track != nil, let script = Bundle.main.path(forResource: "send-command", ofType: "js") else { return }
        #if DEBUG
        guard app == "local.ada.fakeplayer" else { return }   // testler gerçek müziğe dokunmasın
        #endif
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-l", "JavaScript", script, app, String(command.rawValue)]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try? process.run()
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
        reportedPlaying = update.playing ?? false
        guard let title = update.title else {
            track = nil
            isPlaying = false
            setArtwork(nil)
            return
        }
        app = update.app ?? ""
        position = update.elapsed ?? 0
        positionDate = update.timestamp.map { $0 > 0 ? Date(timeIntervalSince1970: $0) : Date() } ?? Date()
        let new = Track(title: title, artist: update.artist ?? "", duration: update.duration ?? 0)
        if track != new { track = new }
        if isPlaying != reportedPlaying { isPlaying = reportedPlaying }
        if let base64 = update.artwork { setArtwork(Data(base64Encoded: base64).flatMap(NSImage.init(data:))) }
    }

    private func setArtwork(_ image: NSImage?) {
        artwork = image
        tint = image?.vividAverage ?? .white
    }

    #if DEBUG
    func fake(playing: Bool, artwork: NSImage) {
        track = Track(title: "Gece Vapuru ile Uzun Bir Yolculuk", artist: "Deneme Grubu", duration: 214)
        position = 73
        positionDate = Date()
        isPlaying = playing
        reportedPlaying = playing
        setArtwork(artwork)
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
