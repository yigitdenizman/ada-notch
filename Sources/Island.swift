import AppKit
import Combine

/// Adanın o an ne göstereceğini ve hangi boyda olacağını belirler.
final class Island: ObservableObject {
    enum Notice: Equatable { case charging, unplugged, lowBattery, timerDone, sent }
    enum Page: CaseIterable { case music, timer, tray }

    /// Açık adanın ölçüleri.
    static let openWidth: CGFloat = 330
    static let bodyHeight: CGFloat = 62

    @Published private(set) var expanded = false
    /// Fare üstüne gelince, açılmadan hemen önceki hafif şişme.
    @Published var swelling = false
    @Published var page = Page.music
    /// Bir dosya çentiğin üstünde sürükleniyor.
    @Published private(set) var dropping = false
    @Published private(set) var notice: Notice?
    @Published var notch = CGSize(width: 185, height: 32)
    /// Siyah yerine arkasını bulanık gösteren cam görünüm.
    @Published var transparent = UserDefaults.standard.object(forKey: "transparent") as? Bool ?? true {
        didSet { UserDefaults.standard.set(transparent, forKey: "transparent") }
    }

    let music = MusicController()
    let battery = BatteryMonitor()
    let countdown = Countdown()
    let tray = Tray()

    private var noticeEnd: DispatchWorkItem?
    private var subscriptions = Set<AnyCancellable>()

    init() {
        for child in [music.objectWillChange, battery.objectWillChange, countdown.objectWillChange, tray.objectWillChange] {
            child.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &subscriptions)
        }
        battery.onPlugChange = { [weak self] plugged in self?.show(plugged ? .charging : .unplugged) }
        battery.onLow = { [weak self] _ in self?.show(.lowBattery) }
        countdown.onFinish = { [weak self] in
            NSSound(named: "Glass")?.play()
            self?.show(.timerDone, for: 6)
        }
        tray.onSent = { [weak self] in self?.show(.sent) }
    }

    func start() {
        music.start()
        battery.start()
    }

    func open() {
        tray.prune()
        music.holdsSelection = true
        page = tray.items.isEmpty ? .music : .tray
        swelling = false
        expanded = true
    }

    func openForDrop() {
        dropping = true
        page = .tray
        swelling = false
        expanded = true
    }

    func drop(_ urls: [URL]) {
        tray.add(urls)
        endDrop()
    }

    func endDrop() { if dropping { dropping = false } }

    func close() {
        swelling = false
        dropping = false
        expanded = false
        music.holdsSelection = false
    }

    func show(_ notice: Notice, for seconds: TimeInterval = 3) {
        noticeEnd?.cancel()
        self.notice = notice
        let end = DispatchWorkItem { [weak self] in self?.notice = nil }
        noticeEnd = end
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: end)
    }

    /// Çalan şarkı yoksa müzik sayfasının yerini zamanlayıcı alır.
    var visiblePage: Page { page == .music && music.track == nil ? .timer : page }

    /// Köşedeki simgelerle geçilebilecek diğer sayfalar.
    var otherPages: [Page] {
        Page.allCases.filter { $0 != visiblePage && ($0 != .music || music.track != nil) }
    }

    /// Çentiğin iki yanında açılan alanların genişliği.
    var wing: CGFloat {
        if notice != nil { return 52 }
        if countdown.isActive { return countdown.remaining(at: Date()) >= 3600 ? 64 : 50 }
        return music.isPlaying || !tray.items.isEmpty ? 32 : 0
    }

    var size: CGSize {
        if expanded { return CGSize(width: Self.openWidth, height: notch.height + Self.bodyHeight) }
        return CGSize(width: notch.width + wing * 2 + (swelling ? 14 : 0), height: notch.height + (swelling ? 5 : 0))
    }
}
