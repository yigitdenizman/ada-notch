import AppKit
import os
import ServiceManagement
import SwiftUI

/// Menü çubuğunun üstünde duran, odağı hiç almayan saydam pencere.
final class IslandPanel: NSPanel {
    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 420, height: 150),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        ignoresMouseEvents = true
        level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 2)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
    }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ rect: NSRect, to screen: NSScreen?) -> NSRect { rect }
}

final class IslandHost: NSHostingView<IslandView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let island = Island()
    private let panel = IslandPanel()
    private var dropView: DropView!
    private var monitors: [Any?] = []
    private var poll: Timer?
    private var hoverStart: Date?
    private var leaveStart: Date?
    /// Fareye basıldığı andaki sürükleme panosu sayacı; değişirse bir şey sürükleniyordur.
    private var pressCount: Int?
    private var draggingFile = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        let host = IslandHost(rootView: IslandView(island: island, openMenu: { [weak self] in self?.openMenu() }))
        host.safeAreaRegions = []
        host.sizingOptions = []
        dropView = DropView(content: host)
        dropView.onDrop = { [weak self] urls in
            self?.draggingFile = false
            self?.island.drop(urls)
        }
        panel.contentView = dropView

        NotificationCenter.default.addObserver(self, selector: #selector(place),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        place()

        #if DEBUG
        if let state = ProcessInfo.processInfo.environment["ADA_STATE"] { return showForTesting(state) }
        #endif

        island.start()
        #if !DEBUG
        enableLoginOnFirstLaunch()
        #endif
        monitors = [
            NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in self?.trackMouse() },
            NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { [weak self] in
                self?.trackDrag($0.type)
            }
        ]
        #if DEBUG
        listenForTestCommands()
        #endif
    }

    func applicationWillTerminate(_ notification: Notification) {
        island.music.stop()
    }

    /// Pencereyi çentikli ekranın üst ortasına oturtur; çentikli ekran yoksa gizler.
    @objc private func place() {
        guard let screen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }),
              let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea else {
            panel.orderOut(nil)
            return
        }
        island.notch = CGSize(width: right.minX - left.maxX, height: screen.safeAreaInsets.top)
        let size = panel.frame.size
        panel.setFrame(NSRect(x: (left.maxX + right.minX) / 2 - size.width / 2,
                              y: screen.frame.maxY - size.height, width: size.width, height: size.height), display: true)
        panel.orderFrontRegardless()
    }

    // MARK: Fare

    private var mouseLocation: NSPoint {
        #if DEBUG
        if let testMouse { return testMouse }
        #endif
        return NSEvent.mouseLocation
    }

    private var buttonDown: Bool {
        #if DEBUG
        if testMouse != nil { return testButtonDown }
        #endif
        return NSEvent.pressedMouseButtons & 1 == 1
    }

    /// Başka bir uygulamadan dosya sürüklendiğini anlar. Panonun içeriğini okumaz, yalnızca türüne bakar.
    private func trackDrag(_ type: NSEvent.EventType) {
        let board = NSPasteboard(name: .drag)
        switch type {
        case .leftMouseDown:
            pressCount = board.changeCount
            draggingFile = false
        case .leftMouseDragged:
            if !draggingFile {
                guard let pressCount, board.changeCount != pressCount,
                      board.availableType(from: DropView.types) != nil else { return }
                draggingFile = true
            }
            trackMouse()
        default:
            pressCount = nil
        }
    }

    private func finishDragIfReleased() {
        guard draggingFile, !buttonDown else { return }
        draggingFile = false
        // Bırakılan dosya birazdan işlenir; dışarıda bırakıldıysa alan kendiliğinden kapanır.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.island.endDrop() }
    }

    /// Ada kapalıyken fare hareketini, üstündeyken kısa aralıklı yoklamayı kullanır.
    /// Pencere yalnızca fare adanın üstündeyken tıklama alır; menü çubuğu hep çalışır kalır.
    private func trackMouse() {
        guard panel.isVisible else { return }
        finishDragIfReleased()
        // Dosya sürüklenirken hedef daha geniştir: çentiği tam tutturmak gerekmez.
        if draggingFile {
            let width = Island.openWidth + 60, height = island.notch.height + Island.bodyHeight + 30
            let zone = NSRect(x: panel.frame.midX - width / 2, y: panel.frame.maxY - height, width: width, height: height + 4)
            if zone.contains(mouseLocation) {
                leaveStart = nil
                panel.ignoresMouseEvents = false
                startPolling()
                if !island.dropping {
                    island.openForDrop()
                    NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                }
                return
            }
        }
        let size = island.size
        let margin: CGFloat = island.expanded ? 10 : 0
        let area = NSRect(x: panel.frame.midX - size.width / 2 - margin, y: panel.frame.maxY - size.height - margin,
                          width: size.width + margin * 2, height: size.height + margin + 4)
        let inside = area.contains(mouseLocation)
        if panel.ignoresMouseEvents == inside { panel.ignoresMouseEvents = !inside }

        if inside {
            leaveStart = nil
            if hoverStart == nil { hoverStart = Date() }
            startPolling()
            guard !island.expanded, !buttonDown else { return }
            if !island.swelling { island.swelling = true }
            if Date().timeIntervalSince(hoverStart!) > 0.14 {
                island.open()
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            }
        } else {
            hoverStart = nil
            if leaveStart == nil { leaveStart = Date() }
            // Raftan dosya dışarı sürüklenirken açık kalsın.
            if island.expanded, !buttonDown || draggingFile, Date().timeIntervalSince(leaveStart!) > 0.25 { island.close() }
            if island.swelling { island.swelling = false }
            if !island.expanded { stopPolling() }
        }
    }

    private func startPolling() {
        guard poll == nil else { return }
        poll = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in self?.trackMouse() }
    }

    private func stopPolling() {
        poll?.invalidate()
        poll = nil
    }

    // MARK: Menü ve açılış

    /// İlk çalıştırmada açılış öğesi olarak kaydolur. Sonrası dişli menüsündeki seçime bağlıdır.
    private func enableLoginOnFirstLaunch() {
        let key = "loginItemConfigured"
        let log = Logger(subsystem: "local.ada.notch", category: "login")
        if !UserDefaults.standard.bool(forKey: key) {
            do {
                try SMAppService.mainApp.register()
                UserDefaults.standard.set(true, forKey: key)
            } catch {
                log.error("register failed: \(error.localizedDescription, privacy: .public)")
            }
        }
        log.notice("login item status \(SMAppService.mainApp.status.rawValue)")
    }

    private func openMenu() {
        let menu = NSMenu()
        let login = NSMenuItem(title: "Mac açılınca başlat", action: #selector(toggleLogin), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        let glass = NSMenuItem(title: "Şeffaf görünüm", action: #selector(toggleTransparency), keyEquivalent: "")
        glass.target = self
        glass.state = island.transparent ? .on : .off
        menu.addItem(glass)
        menu.addItem(login)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Ada'dan çık", action: #selector(NSApplication.terminate(_:)), keyEquivalent: ""))
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    @objc private func toggleTransparency() { island.transparent.toggle() }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = "Açılış ayarı değiştirilemedi"
            alert.informativeText = error.localizedDescription
            NSApp.activate()
            alert.runModal()
        }
    }

    // MARK: Test

    #if DEBUG
    private var testMouse: NSPoint?
    private var testButtonDown = false
    private var realMoves = 0

    /// "ada.test" bildirimiyle gelen komutları uygular: mouse x y, click x y, timer sn, charging, state.
    private func listenForTestCommands() {
        NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in self?.realMoves += 1 }
        DistributedNotificationCenter.default().addObserver(forName: .init("ada.test"), object: nil, queue: .main) { [weak self] note in
            guard let self, let command = note.object as? String else { return }
            let words = command.split(separator: " ").map(String.init)
            let numbers = words.dropFirst().compactMap(Double.init)
            switch words[0] {
            case "mouse":
                testMouse = NSPoint(x: numbers[0], y: numbers[1])
                trackMouse()
            case "click":
                let point = panel.convertPoint(fromScreen: NSPoint(x: numbers[0], y: numbers[1]))
                for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                    panel.sendEvent(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                       windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
                }
            case "timer": island.countdown.startForTesting(seconds: numbers[0])
            case "charging": island.show(.charging)
            case "drag":   // başka uygulamadan dosya sürükleniyormuş gibi
                testButtonDown = true
                draggingFile = true
                testMouse = NSPoint(x: numbers[0], y: numbers[1])
                trackMouse()
            case "release": testButtonDown = false
            case "drop":
                let info = FakeDrag(urls: words.dropFirst().map { URL(fileURLWithPath: $0) })
                print("operation", dropView.draggingEntered(info).rawValue, "performed", dropView.performDragOperation(info))
                testButtonDown = false
            case "airdropcheck":
                print("AirDrop canPerform:", NSSharingService(named: .sendViaAirDrop)?.canPerform(withItems: island.tray.items.map(\.url)) ?? false)
            case "airdrop":
                island.tray.sendWithAirDrop()
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                    print("windows:", NSApp.windows.filter(\.isVisible).map { "\(type(of: $0)) \($0.frame.size) level \($0.level.rawValue)" }, "active", NSApp.isActive)
                    fflush(stdout)
                }
            case "sent": island.tray.sharingService(NSSharingService(named: .sendViaAirDrop)!, didShareItems: island.tray.items.map(\.url))
            case "shot": snapshot(to: words[1])
            case "login": print("login status", SMAppService.mainApp.status.rawValue)
            default: break
            }
            print("[\(command)] expanded=\(island.expanded) size=\(island.size) clickThrough=\(panel.ignoresMouseEvents) polling=\(poll != nil)",
                  "notice=\(String(describing: island.notice)) timer=\(island.countdown.remaining(at: Date())) paused=\(island.countdown.isPaused)",
                  "page=\(island.visiblePage) dropping=\(island.dropping) tray=\(island.tray.items.map(\.url.lastPathComponent)) shown=\(island.music.shownID ?? "-") sources=\(island.music.sources.map { "\($0.id):\($0.isPlaying ? "playing" : "paused")" }) steps=\(island.music.previousStep)/\(island.music.nextStep) at=\(Int(island.music.progress(at: Date()) * (island.music.track?.duration ?? 0))) track=\(island.music.track?.title ?? "-") playing=\(island.music.isPlaying) level=\(panel.level.rawValue) frame=\(panel.frame) realMoves=\(realMoves)")
            fflush(stdout)
        }
    }

    /// ADA_STATE ile istenen görünümü açar, ADA_SNAPSHOT verilmişse PNG'ye yazıp çıkar.
    private func showForTesting(_ state: String) {
        let art = NSImage(size: NSSize(width: 200, height: 200), flipped: false) { rect in
            NSGradient(colors: [.systemIndigo, .systemPink, .systemOrange])!.draw(in: rect, angle: 60)
            return true
        }
        island.battery.start()
        if let kind = ProcessInfo.processInfo.environment["ADA_BACKDROP"] { showBackdrop(kind) }
        if state.contains("music") {
            island.music.fake("a", title: "Gece Vapuru ile Uzun Bir Yolculuk", artist: "Deneme Grubu", name: "YouTube Music",
                              playing: !state.contains("paused"), artwork: art)
        }
        if state.contains("two") {
            let video = NSImage(size: NSSize(width: 200, height: 200), flipped: false) { rect in
                NSGradient(colors: [.systemGreen, .systemTeal])!.draw(in: rect, angle: 30)
                return true
            }
            island.music.fake("b", title: "Çentik nasıl yapılır?", artist: "Deneme Kanalı", name: "Google Chrome",
                              playing: !state.contains("idlevideo"), artwork: video)
        }
        if state.contains("timer") { island.countdown.start(minutes: 25) }
        if state.contains("charging") { island.show(.charging, for: 60) }
        if state.contains("tray") { island.tray.add([URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")]) }
        if state.contains("black") { island.transparent = false }
        if state.contains("done") { island.show(.timerDone, for: 60) }
        if state.contains("low") { island.show(.lowBattery, for: 60) }
        if state.contains("expanded") { island.open() }
        if state.contains("page2") { island.page = .timer }
        if state.contains("dropzone") { island.openForDrop() }
        if state.contains("frames") { return recordOpening() }
        guard let path = ProcessInfo.processInfo.environment["ADA_SNAPSHOT"] else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            self?.snapshot(to: path)
            NSApp.terminate(nil)
        }
    }

    private var backdrop: NSWindow?

    private func showBackdrop(_ kind: String) {
        let window = NSWindow(contentRect: panel.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.level = .statusBar
        window.isReleasedWhenClosed = false
        let image = NSImage(size: panel.frame.size, flipped: false) { rect in
            switch kind {
            case "light": NSColor(white: 0.97, alpha: 1).setFill(); rect.fill()
            case "dark": NSColor(white: 0.08, alpha: 1).setFill(); rect.fill()
            default: NSGradient(colors: [.systemTeal, .systemYellow, .systemPink, .systemPurple])!.draw(in: rect, angle: -25)
            }
            for (i, line) in ["Dosya  Düzen  Görüntü  Pencere  Yardım", "Arkadaki pencerenin yazısı burada duruyor", "İkinci satır, bulanıklık sınansın"].enumerated() {
                (line as NSString).draw(at: NSPoint(x: 30, y: rect.height - 26 - CGFloat(i) * 30),
                                        withAttributes: [.font: NSFont.systemFont(ofSize: 15), .foregroundColor: kind == "dark" ? NSColor.white : .black])
            }
            return true
        }
        window.contentView = NSImageView(image: image)
        window.setFrame(panel.frame, display: true)
        window.orderFrontRegardless()
        backdrop = window
    }

    private func snapshot(to path: String) {
        // Uygulama kendi penceresini izin gerekmeden, ekranda çizildiği hâliyle alabilir.
        typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        if let backdrop {   // cam, arkasındaki pencereyle birlikte çekilir
            typealias CaptureList = @convention(c) (CGRect, CFArray, UInt32) -> Unmanaged<CGImage>?
            var ids: [UnsafeRawPointer?] = [panel.windowNumber, backdrop.windowNumber].map { UnsafeRawPointer(bitPattern: $0) }
            let list = CFArrayCreate(nil, &ids, ids.count, nil)!
            let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImageFromArray")!
            guard let image = unsafeBitCast(symbol, to: CaptureList.self)(.null, list, 1 | 8)?.takeRetainedValue() else { return print("capture failed") }
            try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            return
        }
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"),
              let image = unsafeBitCast(symbol, to: Capture.self)(.null, 8, UInt32(panel.windowNumber), 1 | 8)?.takeRetainedValue() else {
            return print("capture failed")
        }
        let rep = NSBitmapImageRep(cgImage: image)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }

    /// Açılma ve kapanma animasyonunu kare kare ADA_SNAPSHOT-N.png dosyalarına yazar.
    private func recordOpening() {
        let base = ProcessInfo.processInfo.environment["ADA_SNAPSHOT"]!
        let start = Date().addingTimeInterval(1)
        let steps: [(Double, () -> Void)] = [(0, { self.island.swelling = true }), (0.14, { self.island.open() }), (1.0, { self.island.close() })]
        for (at, action) in steps { DispatchQueue.main.asyncAfter(deadline: .now() + 1 + at, execute: action) }
        for (i, at) in [0.10, 0.18, 0.24, 0.30, 0.38, 0.50, 0.90, 1.05, 1.12, 1.20, 1.30, 1.60].enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1 + at) {
                self.snapshot(to: "\(base)-\(i).png")
                print("frame \(i) planned \(at) actual \(Date().timeIntervalSince(start))")
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { NSApp.terminate(nil) }
    }
    #endif
}

#if DEBUG
/// Testte Finder'dan gelen sürüklemenin yerine geçer.
final class FakeDrag: NSObject, NSDraggingInfo {
    let draggingPasteboard = NSPasteboard(name: .init("ada.test.drag"))
    init(urls: [URL]) {
        draggingPasteboard.clearContents()
        draggingPasteboard.writeObjects(urls as [NSURL])
    }
    var draggingDestinationWindow: NSWindow? { nil }
    var draggingSourceOperationMask: NSDragOperation { .copy }
    var draggingLocation: NSPoint { .zero }
    var draggedImageLocation: NSPoint { .zero }
    var draggedImage: NSImage? { nil }
    var draggingSource: Any? { nil }
    var draggingSequenceNumber: Int { 0 }
    var draggingFormation = NSDraggingFormation.default
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }
    func slideDraggedImage(to screenPoint: NSPoint) {}
    func resetSpringLoading() {}
    func enumerateDraggingItems(options: NSDraggingItemEnumerationOptions, for view: NSView?, classes: [AnyClass],
                                searchOptions: [NSPasteboard.ReadingOptionKey: Any],
                                using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
}
#endif

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
