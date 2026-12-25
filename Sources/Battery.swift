import Foundation
import IOKit.ps

/// Pil yüzdesini ve şarj durumunu sistem bildirimleriyle izler.
final class BatteryMonitor: ObservableObject {
    @Published private(set) var level = 100
    @Published private(set) var pluggedIn = false

    var onPlugChange: ((Bool) -> Void)?
    var onLow: ((Int) -> Void)?

    private var source: CFRunLoopSource?

    func start() {
        read(notify: false)
        let context = Unmanaged.passUnretained(self).toOpaque()
        source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            Unmanaged<BatteryMonitor>.fromOpaque(context).takeUnretainedValue().read(notify: true)
        }, context)?.takeRetainedValue()
        if let source { CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode) }
    }

    private func read(notify: Bool) {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return }
        for item in list {
            guard let info = IOPSGetPowerSourceDescription(blob, item)?.takeUnretainedValue() as? [String: Any],
                  info[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let current = info[kIOPSCurrentCapacityKey] as? Int,
                  let max = info[kIOPSMaxCapacityKey] as? Int, max > 0 else { continue }
            let newLevel = Int((Double(current) / Double(max) * 100).rounded())
            let newPlugged = info[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
            let oldLevel = level, oldPlugged = pluggedIn
            if newLevel != oldLevel { level = newLevel }
            if newPlugged != oldPlugged { pluggedIn = newPlugged }
            guard notify else { return }
            if newPlugged != oldPlugged {
                onPlugChange?(newPlugged)
            } else if !newPlugged, [20, 10].contains(where: { oldLevel > $0 && newLevel <= $0 }) {
                onLow?(newLevel)
            }
            return
        }
    }
}
