import Foundation
import AppKit
import IOKit.ps
import ServiceManagement

struct ProcPower: Identifiable {
    let id = UUID()
    let name: String
    let power: Double
}

@MainActor
final class Monitor: ObservableObject {
    static let interval: TimeInterval = 60

    @Published private(set) var samples: [Sample] = []
    @Published private(set) var latest: Sample?
    @Published private(set) var info = BatteryInfo()
    @Published private(set) var summary = Summary()
    @Published private(set) var topProcs: [ProcPower] = []
    @Published private(set) var loadingTop = false
    @Published var launchAtLogin: Bool = SMAppService.mainApp.status == .enabled

    let store = Store()
    private var timer: Timer?
    private var psSource: CFRunLoopSource?
    private var lastAC: Bool?

    init() {
        // first launch: turn on launch-at-login (afterwards the checkbox decides)
        if !UserDefaults.standard.bool(forKey: "loginItemSetup") && Bundle.main.bundlePath.hasSuffix(".app") {
            UserDefaults.standard.set(true, forKey: "loginItemSetup")
            setLaunchAtLogin(true)
        }
        samples = store.load()
        store.rewrite(samples)       // drop rows older than 60 days
        if CommandLine.arguments.contains("--snapshot") {   // offscreen render: show stored data only
            latest = samples.last; info = Sampler.info(); summary = Stats.summary(samples); return
        }
        record(event: "start")
        timer = Timer.scheduledTimer(withTimeInterval: Monitor.interval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.record() }
        }
        timer?.tolerance = 5

        let nc = NSWorkspace.shared.notificationCenter
        nc.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.record(event: "sleep") }
        }
        nc.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.record(event: "wake") }
        }

        // charger plugged / unplugged
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        if let src = IOPSNotificationCreateRunLoopSource({ ctx in
            guard let ctx else { return }
            let me = Unmanaged<Monitor>.fromOpaque(ctx).takeUnretainedValue()
            Task { @MainActor in me.powerSourceChanged() }
        }, ctx)?.takeRetainedValue() {
            psSource = src
            CFRunLoopAddSource(CFRunLoopGetMain(), src, .defaultMode)
        }
    }

    private func powerSourceChanged() {
        guard let s = Sampler.sample() else { return }
        if s.ac != lastAC { record(event: s.ac ? "plug" : "unplug") }
    }

    func record(event: String? = nil) {
        guard let s = Sampler.sample(event: event) else { return }
        lastAC = s.ac
        samples.append(s)
        latest = s
        store.append(s)
        info = Sampler.info()
        summary = Stats.summary(samples)
    }

    /// Refresh when the panel opens (header only, not stored).
    func refreshLive() {
        if let s = Sampler.sample() { latest = s }
        info = Sampler.info()
    }

    var ownRemainingHours: Double? { Stats.remainingHours(samples) }

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("AkkuStat login item: \(error)")
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    /// Top processes by energy impact (top POWER column, 2 s sample).
    func loadTopProcs() {
        guard !loadingTop else { return }
        loadingTop = true
        Task.detached {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/top")
            p.arguments = ["-l", "2", "-s", "2", "-o", "power", "-n", "10", "-stats", "power,command"]
            let pipe = Pipe()
            p.standardOutput = pipe
            p.standardError = FileHandle.nullDevice
            var result: [ProcPower] = []
            do {
                try p.run()
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                let text = String(decoding: data, as: UTF8.self)
                // the second sample is the accurate one (the first reports zeros)
                if let r = text.range(of: "POWER", options: .backwards) {
                    let body = text[r.upperBound...].split(separator: "\n").dropFirst(0)
                    for line in body {
                        let parts = line.trimmingCharacters(in: .whitespaces)
                            .split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
                        guard parts.count == 2, let v = Double(parts[0]) else { continue }
                        let name = parts[1].trimmingCharacters(in: .whitespaces)
                        if v > 0 { result.append(ProcPower(name: name, power: v)) }
                    }
                }
            } catch {}
            let final = Array(result.prefix(8))
            await MainActor.run {
                self.topProcs = final
                self.loadingTop = false
            }
        }
    }

    func openDataFolder() {
        NSWorkspace.shared.open(store.dir)
    }

    func exportCSV() {
        var csv = "time,percent,mAh,max_mAh,mV,mA,watts,brightness,ac,charging,event\n"
        let f = ISO8601DateFormatter()
        f.timeZone = .current
        for s in samples {
            csv += "\(f.string(from: s.t)),\(s.pct),\(s.mAh.map(String.init) ?? ""),\(s.maxmAh.map(String.init) ?? ""),\(s.mV),\(s.mA),\(s.w),\(s.br.map { String(format: "%.3f", $0) } ?? ""),\(s.ac ? 1 : 0),\(s.chg ? 1 : 0),\(s.ev ?? "")\n"
        }
        let url = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("akku-stat.csv")
        try? csv.write(to: url, atomically: true, encoding: .utf8)
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}
