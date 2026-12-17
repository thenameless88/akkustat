import Foundation

/// One battery session: from unplugging to plugging back in.
struct Session: Identifiable {
    var id: Date { start }
    var start: Date
    var end: Date
    var startPct: Int
    var endPct: Int
    var activeSec: Double = 0     // time awake
    var activePct: Double = 0     // % used while awake
    var sleepSec: Double = 0      // asleep / unmeasured time
    var sleepPct: Double = 0      // % used while asleep
    var energyWs: Double = 0      // W·s while awake
    var brSum: Double = 0
    var brSec: Double = 0

    var avgW: Double? { activeSec > 0 ? energyWs / activeSec : nil }
    var avgBr: Double? { brSec > 0 ? brSum / brSec : nil }
    /// Full (100→0%) runtime at this session's pace, in hours.
    var projectedHours: Double? { activePct >= 2 ? activeSec / activePct * 100 / 3600 : nil }
}

struct Summary {
    var sessions: [Session] = []
    var fullChargeHours: Double?     // average runtime on a full charge (awake)
    var drainPerHour: Double?        // %/hour awake
    var avgW: Double?
    var avgBr: Double?
    var sleepDrainPerHour: Double?   // %/hour asleep
    var sleepHours: Double = 0
    var activeHours: Double = 0
    var since: Date?
}

enum Stats {
    /// A gap longer than this between samples counts as sleep (or unmeasured time).
    static let gap: TimeInterval = 180

    static func pctDrop(_ a: Sample, _ b: Sample) -> Double {
        if let am = a.mAh, let bm = b.mAh, let mx = b.maxmAh ?? a.maxmAh, mx > 0 {
            return Double(am - bm) / Double(mx) * 100
        }
        return Double(a.pct - b.pct)
    }

    static func sessions(_ s: [Sample]) -> [Session] {
        var out: [Session] = []
        var cur: Session?
        for i in s.indices {
            let b = s[i]
            if b.ac {
                if let c = cur { out.append(c); cur = nil }
                continue
            }
            guard i > 0 else { cur = Session(start: b.t, end: b.t, startPct: b.pct, endPct: b.pct); continue }
            let a = s[i - 1]
            if a.ac || cur == nil {
                if let c = cur { out.append(c) }
                cur = Session(start: b.t, end: b.t, startPct: b.pct, endPct: b.pct)
                continue
            }
            let dt = b.t.timeIntervalSince(a.t)
            guard dt > 0 else { continue }
            let drop = pctDrop(a, b)
            if dt > gap || b.ev == "wake" {
                cur!.sleepSec += dt
                cur!.sleepPct += drop
            } else {
                cur!.activeSec += dt
                cur!.activePct += drop
                cur!.energyWs += a.w * dt
                if let br = a.br, br > 0 { cur!.brSum += br * dt; cur!.brSec += dt }
            }
            cur!.end = b.t
            cur!.endPct = b.pct
        }
        if let c = cur { out.append(c) }
        return out.filter { $0.end.timeIntervalSince($0.start) > 0 }
    }

    static func summary(_ samples: [Sample], days: Double = 30) -> Summary {
        let from = Date().addingTimeInterval(-days * 86400)
        var sum = Summary()
        sum.since = samples.first?.t
        sum.sessions = sessions(samples).filter { $0.end >= from }
        var aSec = 0.0, aPct = 0.0, e = 0.0, slSec = 0.0, slPct = 0.0, brS = 0.0, brT = 0.0
        for x in sum.sessions where x.activeSec > 0 {
            aSec += x.activeSec; aPct += x.activePct; e += x.energyWs
            slSec += x.sleepSec; slPct += x.sleepPct; brS += x.brSum; brT += x.brSec
        }
        // sleep also counts for sessions with no awake samples
        for x in sum.sessions where x.activeSec == 0 { slSec += x.sleepSec; slPct += x.sleepPct }
        sum.activeHours = aSec / 3600
        sum.sleepHours = slSec / 3600
        if aSec > 600 {
            sum.avgW = e / aSec
            if aPct >= 1 {
                sum.drainPerHour = aPct / aSec * 3600
                sum.fullChargeHours = aSec / aPct * 100 / 3600
            }
        }
        if brT > 0 { sum.avgBr = brS / brT }
        if slSec > 1800 { sum.sleepDrainPerHour = max(0, slPct) / slSec * 3600 }
        return sum
    }

    /// Own estimate: remaining energy / average draw of the last 10 minutes (hours).
    static func remainingHours(_ samples: [Sample]) -> Double? {
        guard let last = samples.last, !last.ac else { return nil }
        let recent = samples.reversed().prefix { !$0.ac && last.t.timeIntervalSince($0.t) < 600 }
        let ws = recent.map(\.w).filter { $0 > 0 }
        guard !ws.isEmpty else { return nil }
        let avgW = ws.reduce(0, +) / Double(ws.count)
        let wh: Double
        if let mAh = last.mAh { wh = Double(mAh) * Double(last.mV) / 1_000_000 }
        else if let mx = last.maxmAh { wh = Double(mx) * Double(last.pct) / 100 * Double(last.mV) / 1_000_000 }
        else { return nil }
        return wh / avgW
    }

    /// For charts: split into segments (new line at gaps or charger changes) and downsample.
    struct Point: Identifiable {
        let id = UUID()
        let t: Date
        let pct: Double
        let w: Double
        let br: Double?
        let ac: Bool
        let seg: Int
    }

    static func chartPoints(_ samples: [Sample], from: Date) -> [Point] {
        let s = samples.filter { $0.t >= from }
        guard !s.isEmpty else { return [] }
        let span = Date().timeIntervalSince(from)
        let bucket = max(30, span / 500)   // at most ~500 points
        var out: [Point] = []
        var seg = 0
        var acc: [Sample] = []
        func flush() {
            guard let f = acc.first else { return }
            let n = Double(acc.count)
            let brs = acc.compactMap(\.br)
            out.append(Point(t: f.t, pct: acc.map { Double($0.pct) }.reduce(0, +) / n,
                             w: acc.map(\.w).reduce(0, +) / n,
                             br: brs.isEmpty ? nil : brs.reduce(0, +) / Double(brs.count),
                             ac: f.ac, seg: seg))
            acc = []
        }
        var prev: Sample?
        for x in s {
            if let p = prev {
                if x.t.timeIntervalSince(p.t) > max(Stats.gap, bucket * 1.5) || x.ac != p.ac {
                    flush(); seg += 1
                } else if let f = acc.first, x.t.timeIntervalSince(f.t) >= bucket {
                    flush()
                }
            }
            acc.append(x)
            prev = x
        }
        flush()
        return out
    }
}
