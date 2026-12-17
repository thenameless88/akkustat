import Foundation
import IOKit
import IOKit.ps
import CoreGraphics

/// One sample. Short keys because it is stored as JSONL.
struct Sample: Codable, Identifiable {
    var id: Date { t }
    let t: Date
    let pct: Int              // displayed charge %
    let mAh: Int?             // current raw capacity
    let maxmAh: Int?          // full raw capacity
    let mV: Int               // voltage
    let mA: Int               // current (negative = discharging)
    let w: Double             // system power draw, W
    let br: Double?           // brightness 0…1 (0 when the display sleeps, nil if unreadable)
    let ac: Bool              // on external power
    let chg: Bool             // charging
    let ev: String?           // event: "wake", "sleep", "plug", "unplug", "start"
}

struct BatteryInfo {
    var cycleCount: Int?
    var designmAh: Int?
    var maxmAh: Int?
    var tempC: Double?
    var systemMinutesLeft: Int?   // macOS estimate (to empty)
    var minutesToFull: Int?
}

enum Sampler {
    static func readBattery() -> [String: Any]? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        var props: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let dict = props?.takeRetainedValue() as? [String: Any] else { return nil }
        return dict
    }

    static func int(_ v: Any?) -> Int? {
        guard let n = v as? NSNumber else { return nil }
        // ioreg may report signed values as unsigned
        let u = n.uint64Value
        if u > UInt64(Int64.max) { return Int(Int64(bitPattern: u)) }
        return n.intValue
    }

    static func sample(event: String? = nil) -> Sample? {
        guard let d = readBattery() else { return nil }
        let bd = d["BatteryData"] as? [String: Any] ?? [:]
        let pt = d["PowerTelemetryData"] as? [String: Any] ?? [:]
        let mV = int(d["Voltage"]) ?? 0
        let mA = int(d["Amperage"]) ?? 0
        let ac = (d["ExternalConnected"] as? Bool) ?? false
        let chg = (d["IsCharging"] as? Bool) ?? false
        var watts: Double
        if let load = int(pt["SystemLoad"]), load > 0 {
            watts = Double(load) / 1000
        } else {
            watts = ac ? 0 : Double(mV) * Double(abs(mA)) / 1_000_000
        }
        watts = (watts * 100).rounded() / 100
        let cur = int(d["AppleRawCurrentCapacity"]) ?? int(bd["AppleRawCurrentCapacity"])
        let max = int(d["AppleRawMaxCapacity"]) ?? int(bd["AppleRawMaxCapacity"])
        return Sample(t: Date(), pct: int(d["CurrentCapacity"]) ?? 0, mAh: cur, maxmAh: max,
                      mV: mV, mA: mA, w: watts, br: Brightness.current(), ac: ac, chg: chg, ev: event)
    }

    static func info() -> BatteryInfo {
        var i = BatteryInfo()
        guard let d = readBattery() else { return i }
        let bd = d["BatteryData"] as? [String: Any] ?? [:]
        i.cycleCount = int(d["CycleCount"])
        i.designmAh = int(d["DesignCapacity"]) ?? int(bd["DesignCapacity"])
        i.maxmAh = int(d["AppleRawMaxCapacity"]) ?? int(bd["AppleRawMaxCapacity"])
        if let t = int(d["Temperature"]) ?? int(bd["Temperature"]) { i.tempC = Double(t) / 100 }
        let est = IOPSGetTimeRemainingEstimate()
        if est > 0 { i.systemMinutesLeft = Int(est / 60) }
        if let ttf = int(d["AvgTimeToFull"]), ttf > 0, ttf < 65535 { i.minutesToFull = ttf }
        return i
    }
}

/// Built-in display brightness via the private DisplayServices framework (Apple Silicon).
enum Brightness {
    private typealias GetFn = @convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32
    private static let getFn: GetFn? = {
        guard let h = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY),
              let sym = dlsym(h, "DisplayServicesGetBrightness") else { return nil }
        return unsafeBitCast(sym, to: GetFn.self)
    }()

    static func builtinDisplay() -> CGDirectDisplayID? {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        // includes sleeping displays
        guard CGGetOnlineDisplayList(16, &ids, &count) == .success else { return nil }
        return ids.prefix(Int(count)).first { CGDisplayIsBuiltin($0) != 0 }
    }

    static func current() -> Double? {
        guard let fn = getFn, let id = builtinDisplay() else { return nil }
        if CGDisplayIsAsleep(id) != 0 { return 0 }
        var v: Float = 0
        guard fn(id, &v) == 0 else { return nil }
        return (Double(v) * 1000).rounded() / 1000
    }
}
