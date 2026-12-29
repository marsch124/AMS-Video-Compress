import Foundation
#if os(macOS)
import IOKit.ps
#else
import UIKit
#endif

/// The battery and the charger (0.6: the queue stops on a low battery and goes on at the charger).
enum Power {
    /// The battery's level (0…1; nil = this device has none, or it cannot be read) and whether the charger is in.
    /// `-battery:<percent>` (tests and pictures): a battery at that level without a charger. With `-demo` alone: no battery.
    /// 0.9, "Pause when hot": how hot the device says it is, in four steps: 0 normal, 1 warm, 2 hot, 3 very hot.
    /// `-heat:<0…3>` (tests and pictures). With `-demo` alone: normal.
    static func heat() -> Int {
        if let h = LaunchArg.value("-heat").flatMap(Int.init) { return h }
        if LaunchArg.has("-demo") { return 0 }
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: return 0
        case .fair: return 1
        case .serious: return 2
        case .critical: return 3
        @unknown default: return 0
        }
    }
    @MainActor static func now() -> (level: Double?, plugged: Bool) {
        if let b = LaunchArg.value("-battery").flatMap(Double.init) { return (b / 100, false) }
        if LaunchArg.has("-demo") { return (nil, true) }
        #if os(macOS)
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(), let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return (nil, true) }
        for s in list {
            guard let d = IOPSGetPowerSourceDescription(blob, s)?.takeUnretainedValue() as? [String: Any], d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let now = d[kIOPSCurrentCapacityKey] as? Int, let full = d[kIOPSMaxCapacityKey] as? Int, full > 0 else { continue }
            return (Double(now) / Double(full), d[kIOPSPowerSourceStateKey] as? String != kIOPSBatteryPowerValue)
        }
        return (nil, true)
        #else
        let d = UIDevice.current
        if !d.isBatteryMonitoringEnabled { d.isBatteryMonitoringEnabled = true }
        // Unknown (a simulator, or the first moment after switching the reading on): never a reason to stop.
        guard d.batteryState != .unknown, d.batteryLevel >= 0 else { return (nil, true) }
        return (Double(d.batteryLevel), d.batteryState != .unplugged)
        #endif
    }
}
