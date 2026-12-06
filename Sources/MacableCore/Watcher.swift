import Foundation
import IOKit

/// Fires `onChange` (debounced, on the main queue) whenever port, transport, PD or USB services appear,
/// disappear, or post a general-interest notification.
public final class RegistryWatcher {
    private var port: IONotificationPortRef?
    private var iterators: [io_iterator_t] = []
    private var interestNotifications: [io_object_t] = []
    private var pending: DispatchWorkItem?
    private let debounce: TimeInterval
    private let onChange: () -> Void

    static let watchedClasses = [
        "IOPort", "IOPortTransportState", "IOPortTransportComponent", "IOPortFeature",
        "IOUSBHostDevice", "IOThunderboltSwitch",
    ]

    public init(debounce: TimeInterval = 0.4, onChange: @escaping () -> Void) {
        self.debounce = debounce
        self.onChange = onChange
    }

    deinit { stop() }

    public func start() {
        guard port == nil, let p = IONotificationPortCreate(kIOMainPortDefault) else { return }
        port = p
        IONotificationPortSetDispatchQueue(p, .main)
        let ctx = Unmanaged.passUnretained(self).toOpaque()

        let matched: IOServiceMatchingCallback = { refcon, iterator in
            guard let refcon else { return }
            let me = Unmanaged<RegistryWatcher>.fromOpaque(refcon).takeUnretainedValue()
            me.drain(iterator, subscribe: true)
            me.schedule()
        }
        let terminated: IOServiceMatchingCallback = { refcon, iterator in
            guard let refcon else { return }
            let me = Unmanaged<RegistryWatcher>.fromOpaque(refcon).takeUnretainedValue()
            me.drain(iterator, subscribe: false)
            me.schedule()
        }

        for cls in Self.watchedClasses {
            for (type, cb) in [(kIOFirstMatchNotification, matched), (kIOTerminatedNotification, terminated)] {
                var it: io_iterator_t = 0
                guard let dict = IOServiceMatching(cls) else { continue }
                if IOServiceAddMatchingNotification(p, type, dict, cb, ctx, &it) == KERN_SUCCESS {
                    iterators.append(it)
                    drain(it, subscribe: type == kIOFirstMatchNotification) // arm + subscribe to existing
                }
            }
        }
        // Battery/adapter changes
        for cls in ["AppleSmartBattery"] {
            var it: io_iterator_t = 0
            if let dict = IOServiceMatching(cls),
               IOServiceGetMatchingServices(kIOMainPortDefault, dict, &it) == KERN_SUCCESS {
                drain(it, subscribe: true)
                IOObjectRelease(it)
            }
        }
    }

    public func stop() {
        pending?.cancel()
        interestNotifications.forEach { IOObjectRelease($0) }
        interestNotifications.removeAll()
        iterators.forEach { IOObjectRelease($0) }
        iterators.removeAll()
        if let port { IONotificationPortDestroy(port) }
        port = nil
    }

    private func drain(_ iterator: io_iterator_t, subscribe: Bool) {
        while true {
            let s = IOIteratorNext(iterator)
            if s == 0 { break }
            if subscribe, let port {
                var n: io_object_t = 0
                let ctx = Unmanaged.passUnretained(self).toOpaque()
                let cb: IOServiceInterestCallback = { refcon, _, _, _ in
                    guard let refcon else { return }
                    Unmanaged<RegistryWatcher>.fromOpaque(refcon).takeUnretainedValue().schedule()
                }
                if IOServiceAddInterestNotification(port, s, kIOGeneralInterest, cb, ctx, &n) == KERN_SUCCESS {
                    interestNotifications.append(n)
                }
            }
            IOObjectRelease(s)
        }
        // Keep the notification list from growing without bound across many plug cycles.
        if interestNotifications.count > 4000 {
            let drop = interestNotifications.prefix(2000)
            drop.forEach { IOObjectRelease($0) }
            interestNotifications.removeFirst(2000)
        }
    }

    private func schedule() {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.onChange() }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + debounce, execute: work)
    }
}
