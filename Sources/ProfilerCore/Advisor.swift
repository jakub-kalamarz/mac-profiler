import Foundation

// Thresholds
let minDays = 3.0
let pressureShare = 0.05        // pressure ≥ warn in >5% of samples
let swapGBLimit = 2.0, swapShare = 0.10
let swapoutsP95Limit = 1_000.0  // pages/min
let ramHeadroom = 1.3
let cpuP95Limit = 0.85
let loadShare = 0.10
let thermalShare = 0.02         // ≥ .serious
let cpuGain = 1.5
let diskFreeShare = 0.10, diskFreeGBLimit = 20.0
let batteryHealthLimit = 0.80, batteryCyclesLimit = 1_000
let ramSteps = [8, 16, 24, 32, 36, 48, 64, 96, 128, 192, 256]
let ssdSteps = [256, 512, 1024, 2048, 4096, 8192]

public enum Reason: String, Equatable { case ram = "RAM", cpu = "CPU", disk = "Disk" }

public struct Verdict: Equatable {
    public var reasons: [Reason] = []
    public var replaceBattery = false
    public var minRAMGB: Int?
    public var minMulti: Int?
    public var minSSDGB: Int?
    public var needsNewMac: Bool { !reasons.isEmpty }
}

public struct Pick: Equatable {
    public var model: MacModel
    public var ramGB: Int
    public var ssdGB: Int

    public var ssdLabel: String { ssdGB >= 1024 ? "\(ssdGB / 1024) TB" : "\(ssdGB) GB" }

    public var amazonURL: URL {
        var c = URLComponents(string: "https://www.amazon.com/s")!
        c.queryItems = [URLQueryItem(name: "k", value: "Apple \(model.name) \(model.chip) \(ramGB)GB \(ssdLabel)")]
        return c.url!
    }
}

public func hoursCollected(_ s: [Sample]) -> Double {
    guard let a = s.first?.t, let b = s.last?.t else { return 0 }
    return b.timeIntervalSince(a) / 3600
}

/// nil until at least `minDays` of samples exist.
public func advise(_ s: [Sample], mac: CurrentMac) -> Verdict? {
    guard hoursCollected(s) >= minDays * 24, let last = s.last else { return nil }
    func share(_ f: (Sample) -> Bool) -> Double { Double(s.filter(f).count) / Double(s.count) }
    var v = Verdict()

    if share({ $0.pressure >= 2 }) > pressureShare
        || share({ $0.swapGB > swapGBLimit }) > swapShare
        || p95(s.map(\.swapoutsPerMin)) > swapoutsP95Limit {
        v.reasons.append(.ram)
        let need = Int((p95(s.map { $0.usedMemGB + $0.swapGB }) * ramHeadroom).rounded(.up))
        v.minRAMGB = ramSteps.first { $0 >= need && $0 > mac.ramGB } ?? ramSteps.last!
    }

    if p95(s.map(\.cpuP)) > cpuP95Limit
        || share({ $0.load1 > Double(mac.cores) }) > loadShare
        || share({ $0.thermal >= ProcessInfo.ThermalState.serious.rawValue }) > thermalShare {
        v.reasons.append(.cpu)
        v.minMulti = chipMultiScore[mac.chip].map { Int(Double($0) * cpuGain) }
    }

    if last.diskTotalGB > 0, last.diskFreeGB < last.diskTotalGB * diskFreeShare || last.diskFreeGB < diskFreeGBLimit {
        v.reasons.append(.disk)
        v.minSSDGB = ssdSteps.first { Double($0) > last.diskTotalGB * 1.1 } ?? ssdSteps.last!
    }

    if let h = last.batteryHealth, h < batteryHealthLimit { v.replaceBattery = true }
    if let c = last.batteryCycles, c > batteryCyclesLimit { v.replaceBattery = true }
    return v
}

/// Cheapest model that meets every minimum, with the smallest RAM/SSD config that does.
// shortcut: compares base prices only (no per-config upgrade pricing), fine while the table has no config prices
public func pick(_ v: Verdict, from lineup: [MacModel] = macLineup) -> Pick? {
    guard v.needsNewMac else { return nil }
    return lineup
        .filter { $0.multi >= (v.minMulti ?? 0) }
        .sorted { $0.priceUSD < $1.priceUSD }
        .lazy
        .compactMap { m -> Pick? in
            guard let ram = m.ramGB.first(where: { $0 >= (v.minRAMGB ?? 0) }),
                  let ssd = m.ssdGB.first(where: { $0 >= (v.minSSDGB ?? 0) }) else { return nil }
            return Pick(model: m, ramGB: ram, ssdGB: ssd)
        }
        .first
}

func p95(_ xs: [Double]) -> Double {
    guard !xs.isEmpty else { return 0 }
    let sorted = xs.sorted()
    return sorted[min(sorted.count - 1, Int(Double(sorted.count) * 0.95))]
}
