import Foundation

/// Tek bir geri sayım. Kalan süre bitiş tarihinden hesaplandığı için uyku sonrası da doğru kalır.
final class Countdown: ObservableObject {
    @Published private(set) var total: TimeInterval = 0
    @Published private(set) var endDate: Date?
    @Published private(set) var pausedRemaining: TimeInterval?

    var onFinish: (() -> Void)?
    private var timer: Timer?

    var isActive: Bool { endDate != nil || pausedRemaining != nil }
    var isPaused: Bool { pausedRemaining != nil }

    func remaining(at date: Date) -> TimeInterval {
        if let pausedRemaining { return pausedRemaining }
        guard let endDate else { return 0 }
        return max(0, endDate.timeIntervalSince(date))
    }

    func start(minutes: Int) {
        total = TimeInterval(minutes * 60)
        run(for: total)
    }

    func togglePause() {
        if let left = pausedRemaining {
            run(for: left)
        } else if endDate != nil {
            pausedRemaining = remaining(at: Date())
            endDate = nil
            timer?.invalidate()
        }
    }

    func addMinute() {
        total += 60
        if let left = pausedRemaining { pausedRemaining = left + 60 } else { run(for: remaining(at: Date()) + 60) }
    }

    func cancel() {
        timer?.invalidate()
        endDate = nil
        pausedRemaining = nil
    }

    private func run(for seconds: TimeInterval) {
        timer?.invalidate()
        pausedRemaining = nil
        let end = Date().addingTimeInterval(seconds)
        endDate = end
        let timer = Timer(fire: end, interval: 0, repeats: false) { [weak self] _ in
            self?.cancel()
            self?.onFinish?()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    #if DEBUG
    func startForTesting(seconds: TimeInterval) { total = seconds; run(for: seconds) }
    #endif

    static func format(_ seconds: TimeInterval) -> String {
        let s = Int(seconds.rounded(.up))
        return s >= 3600
            ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
            : String(format: "%d:%02d", s / 60, s % 60)
    }
}
