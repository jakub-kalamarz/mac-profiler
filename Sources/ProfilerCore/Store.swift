import Foundation

/// Samples as JSON lines in Application Support, kept for 30 days.
public enum Store {
    public static var url: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Profiler", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("samples.jsonl")
    }

    private static let encoder: JSONEncoder = { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; return e }()
    private static let decoder: JSONDecoder = { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }()

    public static func append(_ s: Sample) {
        guard var line = try? encoder.encode(s) else { return }
        line.append(0x0A)
        if let h = try? FileHandle(forWritingTo: url) {
            defer { try? h.close() }
            _ = try? h.seekToEnd()
            try? h.write(contentsOf: line)
        } else {
            try? line.write(to: url)
        }
    }

    /// Loads the last 30 days and rewrites the file without older lines.
    public static func loadAndPrune(now: Date = Date()) -> [Sample] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        let lines = data.split(separator: 0x0A)
        let cutoff = now.addingTimeInterval(-30 * 86400)
        let samples = lines.compactMap { try? decoder.decode(Sample.self, from: Data($0)) }.filter { $0.t >= cutoff }
        if samples.count < lines.count {
            let kept = samples.compactMap { try? encoder.encode($0) }
            try? Data(kept.joined(separator: [0x0A]) + [0x0A]).write(to: url, options: .atomic)
        }
        return samples
    }
}
