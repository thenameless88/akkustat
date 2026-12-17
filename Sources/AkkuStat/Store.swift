import Foundation

/// Sample storage: ~/Library/Application Support/AkkuStat/samples.jsonl
final class Store {
    static let keepDays: Double = 60
    let dir: URL
    let file: URL
    private let enc: JSONEncoder = {
        let e = JSONEncoder(); e.dateEncodingStrategy = .secondsSince1970; return e
    }()
    private let dec: JSONDecoder = {
        let d = JSONDecoder(); d.dateDecodingStrategy = .secondsSince1970; return d
    }()

    init() {
        dir = ProcessInfo.processInfo.environment["AKKUSTAT_DIR"].map { URL(fileURLWithPath: $0) } ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AkkuStat", isDirectory: true)
        file = dir.appendingPathComponent("samples.jsonl")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    func load() -> [Sample] {
        guard let data = try? Data(contentsOf: file) else { return [] }
        let cutoff = Date().addingTimeInterval(-Store.keepDays * 86400)
        var out: [Sample] = []
        for line in data.split(separator: UInt8(ascii: "\n")) {
            if let s = try? dec.decode(Sample.self, from: Data(line)), s.t >= cutoff { out.append(s) }
        }
        out.sort { $0.t < $1.t }
        return out
    }

    func append(_ s: Sample) {
        guard var line = try? enc.encode(s) else { return }
        line.append(UInt8(ascii: "\n"))
        if let h = try? FileHandle(forWritingTo: file) {
            h.seekToEndOfFile(); h.write(line); try? h.close()
        } else {
            try? line.write(to: file)
        }
    }

    /// Drops old rows (at launch).
    func rewrite(_ samples: [Sample]) {
        var data = Data()
        for s in samples { if let l = try? enc.encode(s) { data.append(l); data.append(UInt8(ascii: "\n")) } }
        try? data.write(to: file, options: .atomic)
    }
}
