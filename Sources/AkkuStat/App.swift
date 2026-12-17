import SwiftUI
import Charts
import ServiceManagement

@main
struct AkkuStatApp: App {
    @StateObject private var mon = Monitor()

    init() {
        let a = CommandLine.arguments
        if a.contains("--login-status") {
            print("login item status:", SMAppService.mainApp.status.rawValue, "(1 = enabled, 2 = requires approval)")
            exit(0)
        }
        if let i = a.firstIndex(of: "--lang"), i + 1 < a.count {
            UserDefaults.standard.set(a[i + 1], forKey: Lang.key)
        }
        // Developer aid: AkkuStat --snapshot out.png [--lang hu] renders the panel offscreen
        if let i = a.firstIndex(of: "--snapshot"), i + 1 < a.count {
            let path = a[i + 1]
            DispatchQueue.main.async {
                let mon = Monitor()
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                    let r = ImageRenderer(content: ContentView().environmentObject(mon)
                        .background(Color(nsColor: .windowBackgroundColor)))
                    r.scale = 2
                    if let img = r.nsImage, let tiff = img.tiffRepresentation,
                       let rep = NSBitmapImageRep(data: tiff),
                       let png = rep.representation(using: .png, properties: [:]) {
                        try? png.write(to: URL(fileURLWithPath: path))
                    }
                    exit(0)
                }
            }
            return
        }
        // Only one copy in the menu bar
        let me = ProcessInfo.processInfo.processIdentifier
        if NSWorkspace.shared.runningApplications.contains(where: {
            $0.processIdentifier != me && $0.bundleURL?.standardizedFileURL == Bundle.main.bundleURL.standardizedFileURL
        }) {
            exit(0)
        }
    }

    var body: some Scene {
        MenuBarExtra {
            ContentView().environmentObject(mon)
        } label: {
            Text(mon.latest.map { String(format: "%.0f W", $0.w) } ?? "– W")
        }
        .menuBarExtraStyle(.window)
    }
}

enum TimeRange: String, CaseIterable, Identifiable {
    case h3, h12, h24, d7
    var id: String { rawValue }
    var label: String {
        switch self {
        case .h3: L("3 hours", "3 óra"); case .h12: L("12 hours", "12 óra")
        case .h24: L("24 hours", "24 óra"); case .d7: L("7 days", "7 nap")
        }
    }
    var seconds: TimeInterval {
        switch self { case .h3: 3 * 3600; case .h12: 12 * 3600; case .h24: 86400; case .d7: 7 * 86400 }
    }
}

/// Segmented control built from plain views (also renders in snapshots).
struct Seg<T: Hashable>: View {
    let items: [(T, String)]
    @Binding var sel: T
    var body: some View {
        HStack(spacing: 2) {
            ForEach(items, id: \.0) { item in
                Text(item.1)
                    .font(.caption.weight(sel == item.0 ? .semibold : .regular))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                    .background(RoundedRectangle(cornerRadius: 5)
                        .fill(sel == item.0 ? Color.accentColor.opacity(0.25) : .clear))
                    .contentShape(Rectangle())
                    .onTapGesture { sel = item.0 }
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(0.07)))
    }
}

struct ContentView: View {
    @EnvironmentObject var mon: Monitor
    @State private var range: TimeRange = .h12
    @AppStorage(Lang.key) private var lang = "en"

    var body: some View {
        let from = Date().addingTimeInterval(-range.seconds)
        let pts = Stats.chartPoints(mon.samples, from: from)
        VStack(alignment: .leading, spacing: 12) {
            header
            Seg(items: TimeRange.allCases.map { ($0, $0.label) }, sel: $range)

            if pts.count < 2 {
                Text(L("Collecting data – one sample every 30 seconds. The curves will appear here in a few minutes.",
                       "Még gyűlnek az adatok – 30 másodpercenként mérek. Pár perc múlva itt lesznek a görbék."))
                    .foregroundStyle(.secondary).font(.callout)
                    .frame(maxWidth: .infinity, minHeight: 120)
            } else {
                ChargeChart(pts: pts, from: from)
                PowerChart(pts: pts, from: from)
            }
            Divider()
            stats
            Divider()
            sessions
            Divider()
            topProcs
            Divider()
            footer
        }
        .padding(14)
        .frame(width: 480)
        .environment(\.locale, Lang.locale)
        .id(lang)   // redraw everything when the language changes
        .onAppear { if !CommandLine.arguments.contains("--snapshot") { mon.refreshLive() } }
    }

    // MARK: header

    var header: some View {
        let s = mon.latest
        return HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(s.map { "\($0.pct)%" } ?? "–").font(.system(size: 30, weight: .semibold, design: .rounded))
                Text(s.map { $0.ac ? ($0.chg ? L("Charging", "Tölt") : L("On power, not charging", "Tápon, nem tölt"))
                                   : L("On battery", "Akkuról") } ?? "")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                if let s {
                    Text(String(format: "%.1f W", s.w)).font(.title3.monospacedDigit())
                    if let br = s.br {
                        Text(L("Brightness", "Fényerő") + " \(Int((br * 100).rounded()))%")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(L("Time remaining", "Hátralévő idő")).font(.caption).foregroundStyle(.secondary)
                if s?.ac == true {
                    Text(mon.info.minutesToFull.map { L("full in ", "teli: ") + (Double($0) / 60).hm } ?? "–").font(.title3)
                } else {
                    Text(mon.info.systemMinutesLeft.map { (Double($0) / 60).hm } ?? L("calculating…", "számol…")).font(.title3)
                    if let own = mon.ownRemainingHours {
                        Text(L("at current draw: ", "most mért fogyasztással: ") + own.hm)
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                    if let d = mon.summary.drainPerHour, let p = s?.pct {
                        Text(L("at your average use: ", "átlagos használattal: ") + (Double(p) / d).hm)
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    // MARK: stats

    var stats: some View {
        let sm = mon.summary
        let i = mon.info
        return VStack(alignment: .leading, spacing: 6) {
            Text(L("Averages (last 30 days, on battery only)", "Átlagok (utolsó 30 nap, csak akkuról)")).font(.headline)
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 4) {
                GridRow {
                    stat(L("Runtime on a full charge", "Üzemidő egy teljes töltéssel"), sm.fullChargeHours?.hm)
                    stat(L("Drain while in use", "Merülés használat közben"),
                         sm.drainPerHour.map { String(format: L("%.1f %%/hour", "%.1f %%/óra"), $0) })
                }
                GridRow {
                    stat(L("Average power draw", "Átlagfogyasztás"), sm.avgW.map { String(format: "%.1f W", $0) })
                    stat(L("Average brightness", "Átlagos fényerő"), sm.avgBr.map { "\(Int(($0 * 100).rounded()))%" })
                }
                GridRow {
                    stat(L("Drain while asleep", "Merülés alvás közben"),
                         sm.sleepDrainPerHour.map { String(format: L("%.2f %%/hour", "%.2f %%/óra"), $0) })
                    stat(L("Measured on battery", "Mért idő akkuról"),
                         sm.activeHours > 0.05 ? sm.activeHours.hm + L(" (+ asleep ", " (+ alvás ") + sm.sleepHours.hm + ")" : nil)
                }
                GridRow {
                    let health = (i.maxmAh != nil && i.designmAh != nil) ? Double(i.maxmAh!) / Double(i.designmAh!) * 100 : nil
                    stat(L("Battery health", "Akku állapota"),
                         health.map { String(format: "%.0f%% (%d / %d mAh)", $0, i.maxmAh!, i.designmAh!) })
                    stat(L("Cycle count / temperature", "Ciklusszám / hőmérséklet"),
                         "\(i.cycleCount.map(String.init) ?? "–")" + (i.tempC.map { String(format: " · %.0f °C", $0) } ?? ""))
                }
            }
            if let since = sm.since {
                Text(L("Measuring since: ", "Mérés kezdete: ")
                     + since.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(Lang.locale)))
                    .font(.caption2).foregroundStyle(.tertiary)
            }
        }
    }

    func stat(_ label: String, _ value: String?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value ?? L("not enough data yet", "még nincs elég adat"))
                .font(value == nil ? .caption : .body.monospacedDigit())
                .foregroundStyle(value == nil ? .tertiary : .primary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: sessions

    var sessions: some View {
        let list = mon.summary.sessions.filter { $0.activeSec > 300 }.suffix(5).reversed()
        return VStack(alignment: .leading, spacing: 4) {
            Text(L("Recent discharges", "Utolsó lemerítések")).font(.headline)
            if list.isEmpty {
                Text(L("No measurable battery session yet.", "Még nem volt mérhető akkus szakasz."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            ForEach(Array(list)) { x in
                HStack {
                    Text(x.start.formatted(Date.FormatStyle().month(.abbreviated).day().hour().minute().locale(Lang.locale)))
                        .frame(width: 100, alignment: .leading)
                    Text("\(x.startPct)→\(x.endPct)%").frame(width: 70, alignment: .leading)
                    Text((x.activeSec / 3600).hm).frame(width: 60, alignment: .leading)
                    Text(x.avgW.map { String(format: "%.1f W", $0) } ?? "–").frame(width: 50, alignment: .leading)
                    Text(x.avgBr.map { "☀︎\(Int(($0 * 100).rounded()))%" } ?? "").frame(width: 45, alignment: .leading)
                    Text(x.projectedHours.map { "≈ \($0.hm)" } ?? "").foregroundStyle(.secondary)
                }
                .font(.caption.monospacedDigit())
            }
            if !list.isEmpty {
                Text(L("start · charge · awake time · avg W · brightness · projected full-charge runtime",
                       "kezdés · töltöttség · ébren töltött idő · átlag W · fényerő · teljes töltéssel ennyi lett volna"))
                    .font(.caption2).foregroundStyle(.tertiary)
            }
        }
    }

    // MARK: processes

    var topProcs: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(L("What's using power now?", "Mi fogyaszt most?")).font(.headline)
                Spacer()
                if mon.loadingTop { ProgressView().controlSize(.small) }
                Button(L("Measure", "Mérés")) { mon.loadTopProcs() }.disabled(mon.loadingTop)
            }
            if mon.topProcs.isEmpty {
                Text(L("Press Measure to list the top processes by energy impact (takes 2 s).",
                       "Az energiaigény szerinti top folyamatokhoz nyomd meg a Mérés gombot (2 mp)."))
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                let mx = mon.topProcs.map(\.power).max() ?? 1
                ForEach(mon.topProcs) { p in
                    HStack {
                        Text(p.name).lineLimit(1).frame(width: 170, alignment: .leading)
                        GeometryReader { g in
                            Capsule().fill(.orange.opacity(0.7))
                                .frame(width: max(2, g.size.width * p.power / mx))
                        }.frame(height: 6)
                        Text(String(format: "%.1f", p.power)).frame(width: 44, alignment: .trailing)
                    }
                    .font(.caption.monospacedDigit())
                }
                Text(L("“Energy impact” value from top, not watts.", "„Energy impact” érték (top), nem watt."))
                    .font(.caption2).foregroundStyle(.tertiary)
            }
        }
    }

    // MARK: footer

    var footer: some View {
        VStack(spacing: 8) {
            HStack {
                Toggle(L("Launch at login", "Indítás bejelentkezéskor"), isOn: Binding(
                    get: { mon.launchAtLogin }, set: { mon.setLaunchAtLogin($0) }))
                    .toggleStyle(.checkbox)
                Spacer()
                Button(L("Export CSV", "Export CSV")) { mon.exportCSV() }
                Button(L("Data folder", "Adatmappa")) { mon.openDataFolder() }
            }
            HStack {
                Text(L("Language", "Nyelv")).foregroundStyle(.secondary)
                Seg(items: [("en", "English"), ("hu", "Magyar")], sel: $lang).frame(width: 170)
                Spacer()
                Button(L("Quit", "Kilépés")) { NSApp.terminate(nil) }
            }
        }
        .font(.caption)
    }
}

// MARK: - Charts

private let brColor = Color.yellow
private let pctColor = Color.green
private let acColor = Color.blue
private let wColor = Color.orange

private func timeAxis(_ from: Date) -> some AxisContent {
        AxisMarks(values: .automatic(desiredCount: 6)) { v in
            AxisGridLine(); AxisTick()
            AxisValueLabel {
                if let d = v.as(Date.self), Date().timeIntervalSince(d) > Date().timeIntervalSince(from) * 0.12 {
                    Text(Date().timeIntervalSince(from) > 2 * 86400
                         ? d.formatted(Date.FormatStyle().month(.defaultDigits).day().locale(Lang.locale))
                         : d.formatted(Date.FormatStyle().hour(.twoDigits(amPM: .omitted)).minute().locale(Lang.locale)))
                }
            }
        }
}

struct ChargeChart: View {
    let pts: [Stats.Point]
    let from: Date
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 10) {
                Text(L("Discharge curve", "Merülési görbe")).font(.headline)
                legend(pctColor, L("battery %", "akku %"))
                legend(acColor, L("on charger", "töltőn"))
                legend(brColor, L("brightness %", "fényerő %"))
            }
            Chart {
                ForEach(pts) { p in
                    if let br = p.br {
                        AreaMark(x: .value("t", p.t), y: .value("br", br * 100), series: .value("s", "br\(p.seg)"))
                            .foregroundStyle(brColor.opacity(0.18))
                            .interpolationMethod(.stepEnd)
                    }
                }
                ForEach(pts) { p in
                    LineMark(x: .value("t", p.t), y: .value("%", p.pct), series: .value("s", "p\(p.seg)"))
                        .foregroundStyle(p.ac ? acColor : pctColor)
                        .lineStyle(StrokeStyle(lineWidth: 2))
                }
            }
            .chartYScale(domain: 0...100)
            .chartXScale(domain: from...Date())
            .chartXAxis { timeAxis(from) }
            .chartYAxis { AxisMarks(values: [0, 25, 50, 75, 100]) { v in
                AxisGridLine(); AxisValueLabel { Text("\(v.as(Int.self) ?? 0)%") } } }
            .frame(height: 140)
        }
    }
}

struct PowerChart: View {
    let pts: [Stats.Point]
    let from: Date
    var body: some View {
        let maxW = max(10, (pts.map(\.w).max() ?? 10) * 1.1)
        let scale = maxW / 100   // brightness % → W axis
        let avg = pts.filter { !$0.ac }.map(\.w)
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 10) {
                Text(L("Power draw", "Fogyasztás")).font(.headline)
                legend(wColor, "W")
                legend(brColor, L("brightness % (right axis)", "fényerő % (jobb tengely)"))
                if !avg.isEmpty {
                    Text(String(format: L("avg on battery: %.1f W", "átlag akkuról: %.1f W"), avg.reduce(0, +) / Double(avg.count)))
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            Chart {
                ForEach(pts) { p in
                    if let br = p.br {
                        LineMark(x: .value("t", p.t), y: .value("br", br * 100 * scale), series: .value("s", "br\(p.seg)"))
                            .foregroundStyle(brColor.opacity(0.8))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 2]))
                            .interpolationMethod(.stepEnd)
                    }
                }
                ForEach(pts) { p in
                    AreaMark(x: .value("t", p.t), y: .value("W", p.w), series: .value("s", "w\(p.seg)"))
                        .foregroundStyle(wColor.opacity(0.25))
                    LineMark(x: .value("t", p.t), y: .value("W", p.w), series: .value("s", "w\(p.seg)"))
                        .foregroundStyle(wColor)
                        .lineStyle(StrokeStyle(lineWidth: 1.5))
                }
            }
            .chartYScale(domain: 0...maxW)
            .chartXScale(domain: from...Date())
            .chartXAxis { timeAxis(from) }
            .chartYAxis {
                AxisMarks(position: .leading) { v in
                    AxisGridLine(); AxisValueLabel { Text("\(Int(v.as(Double.self) ?? 0)) W") } }
                AxisMarks(position: .trailing, values: [0, 25, 50, 75, 100].map { Double($0) * scale }) { v in
                    AxisValueLabel { Text("\(Int(((v.as(Double.self) ?? 0) / scale).rounded()))%") } }
            }
            .frame(height: 120)
        }
    }
}

@ViewBuilder
func legend(_ c: Color, _ t: String) -> some View {
    HStack(spacing: 3) {
        RoundedRectangle(cornerRadius: 1).fill(c).frame(width: 10, height: 3)
        Text(t).font(.caption2).foregroundStyle(.secondary)
    }
}
