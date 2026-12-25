import AppKit
import QuickLookThumbnailing

/// Çentiğe bırakılan dosyalar. Dosyalar yerinde kalır, raf yalnızca yollarını tutar.
final class Tray: NSObject, ObservableObject, NSSharingServiceDelegate {
    struct Item: Identifiable, Equatable {
        let url: URL
        var thumbnail: NSImage
        var id: URL { url }
    }

    @Published private(set) var items: [Item] = []
    var onSent: (() -> Void)?
    private var service: NSSharingService?

    func add(_ urls: [URL]) {
        for url in urls.map(\.standardizedFileURL) where !items.contains(where: { $0.url == url }) {
            items.append(Item(url: url, thumbnail: NSWorkspace.shared.icon(forFile: url.path)))
            let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 80, height: 80), scale: 2,
                                                       representationTypes: .thumbnail)
            QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { [weak self] result, _ in
                guard let image = result?.nsImage else { return }   // önizleme yoksa dosya simgesi kalır
                DispatchQueue.main.async {
                    guard let self, let index = self.items.firstIndex(where: { $0.url == url }) else { return }
                    self.items[index].thumbnail = image
                }
            }
        }
    }

    func remove(_ item: Item) { items.removeAll { $0.id == item.id } }
    func clear() { items.removeAll() }

    /// Bu arada silinmiş veya taşınmış dosyaları raftan düşürür.
    func prune() {
        let existing = items.filter { FileManager.default.fileExists(atPath: $0.url.path) }
        if existing.count != items.count { items = existing }
    }

    // MARK: AirDrop

    /// Raftakileri göndermek için macOS'un AirDrop penceresini açar; alıcıyı kullanıcı seçer.
    func sendWithAirDrop() {
        prune()
        let urls = items.map(\.url)
        guard !urls.isEmpty, let service = NSSharingService(named: .sendViaAirDrop),
              service.canPerform(withItems: urls) else { return openAirDropWindow() }
        service.delegate = self
        self.service = service
        NSApp.activate()
        service.perform(withItems: urls)
    }

    /// Finder'ın AirDrop penceresi: Mac'in kimlere göründüğü oradan seçilir.
    func openAirDropWindow() {
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app/Contents/Applications/AirDrop.app"))
    }

    func sharingService(_ sharingService: NSSharingService, didShareItems shared: [Any]) {
        let sent = Set(shared.compactMap { ($0 as? URL)?.standardizedFileURL })
        items.removeAll { sent.contains($0.url) }
        service = nil
        onSent?()
    }

    func sharingService(_ sharingService: NSSharingService, didFailToShareItems items: [Any], error: Error) {
        service = nil   // vazgeçildi veya gönderilemedi: dosyalar rafta kalır
    }
}

/// Adanın içerik görünümü; Finder'dan ve uygulamalardan sürüklenen dosyaları kabul eder.
final class DropView: NSView {
    static let promiseTypes = NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) }
    static let types = [.fileURL] + promiseTypes

    var onDrop: (([URL]) -> Void)?
    private let promiseQueue = OperationQueue()

    init(content: NSView) {
        super.init(frame: content.frame)
        content.autoresizingMask = [.width, .height]
        addSubview(content)
        registerForDraggedTypes(Self.types)
    }
    required init?(coder: NSCoder) { fatalError() }

    // Raftan dışarı sürüklenen dosya yeniden rafa düşmesin.
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { sender.draggingSource == nil ? .copy : [] }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { draggingEntered(sender) }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let board = sender.draggingPasteboard
        if let urls = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            onDrop?(urls)
            return true
        }
        // Fotoğraflar ve tarayıcılar dosyayı ancak bırakınca üretir.
        guard let promises = board.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver],
              !promises.isEmpty else { return false }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Ada-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for promise in promises {
            promise.receivePromisedFiles(atDestination: folder, options: [:], operationQueue: promiseQueue) { [weak self] url, error in
                if error == nil { DispatchQueue.main.async { self?.onDrop?([url]) } }
            }
        }
        return true
    }
}
