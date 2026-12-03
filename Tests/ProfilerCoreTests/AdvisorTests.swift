import Foundation
import Testing
@testable import ProfilerCore

let m1Pro = CurrentMac(chip: "Apple M1 Pro", ramGB: 16, cores: 10)

/// 4 days of hourly samples; `tweak` edits each one.
func days(_ tweak: (inout Sample, Int) -> Void = { _, _ in }) -> [Sample] {
    (0..<96).map { i in
        var s = Sample(t: Date(timeIntervalSince1970: Double(i) * 3600), pressure: 1, usedMemGB: 9, swapGB: 0.2,
                       swapoutsPerMin: 0, cpuP: 0.3, cpuE: 0.2, load1: 3, thermal: 0,
                       diskFreeGB: 200, diskTotalGB: 494, batteryHealth: 0.9, batteryCycles: 300)
        tweak(&s, i)
        return s
    }
}

@Test func waitsForThreeDays() {
    #expect(advise(Array(days().prefix(48)), mac: m1Pro) == nil)
}

@Test func healthyMacKeeps() throws {
    let v = try #require(advise(days(), mac: m1Pro))
    #expect(!v.needsNewMac && !v.replaceBattery)
    #expect(pick(v) == nil)
}

@Test func ramShortageAsksForMoreRAM() throws {
    let v = try #require(advise(days { s, i in if i % 5 == 0 { s.pressure = 2; s.usedMemGB = 15; s.swapGB = 6 } }, mac: m1Pro))
    #expect(v.reasons == [.ram])
    #expect(v.minRAMGB == 32) // p95 of 21 GB × 1.3 = 27.3, rounded up to 32
    let p = try #require(pick(v))
    #expect(p.model.priceUSD == 899 && p.ramGB == 32) // cheapest: Mac mini with 32 GB
}

@Test func cpuShortageNeedsFasterChip() throws {
    let v = try #require(advise(days { s, i in if i % 4 == 0 { s.cpuP = 0.97; s.load1 = 14 } }, mac: m1Pro))
    #expect(v.reasons == [.cpu])
    #expect(v.minMulti == 18_450)
    let p = try #require(pick(v))
    #expect(p.model.chip == "M5 Pro" && p.model.priceUSD == 1_699)
}

@Test func fullDiskNeedsBiggerSSD() throws {
    let v = try #require(advise(days { s, _ in s.diskFreeGB = 15 }, mac: m1Pro))
    #expect(v.reasons == [.disk] && v.minSSDGB == 1024)
}

@Test func wornBatteryIsNotANewMac() throws {
    let v = try #require(advise(days { s, _ in s.batteryHealth = 0.75 }, mac: m1Pro))
    #expect(v.replaceBattery && !v.needsNewMac)
}

@Test func nothingFitsReturnsNil() {
    let v = Verdict(reasons: [.ram], minRAMGB: 256)
    #expect(pick(v) == nil)
}

@Test func samplerReadsRealValues() {
    let s = Sampler().sample()
    #expect(s.usedMemGB > 0 && s.diskTotalGB > 0 && (1...4).contains(s.pressure))
}

@Test func samplerReadsAppsAndNetwork() {
    let sampler = Sampler()
    _ = (0..<2_000_000).reduce(0, &+) // burn a little CPU so this test process shows up
    let s = sampler.sample()
    let apps = s.apps ?? []
    #expect(!apps.isEmpty && apps.count <= 10 && Set(apps.map(\.name)).count == apps.count)
    #expect(apps.contains { $0.memGB > 0 })
    #expect((s.netInMB ?? -1) >= 0 && (s.netOutMB ?? -1) >= 0)
}

@Test func statsPageIsSelfContained() throws {
    // a week of 5-minute samples with a workday rhythm, a sleep gap and some apps
    var rng = SystemRandomNumberGenerator()
    let now = Date()
    let samples: [Sample] = (0..<2016).compactMap { i in
        if (1200..<1300).contains(i) { return nil }
        let t = now.addingTimeInterval(Double(i - 2016) * 300)
        let h = Calendar.current.component(.hour, from: t), day = (8..<19).contains(h) ? 1.0 : 0.3
        let r = { Double.random(in: 0...1, using: &rng) }
        let apps = [("Google Chrome", 1.2, 3.1), ("Xcode", 0.9, 2.4), ("Docker", 0.6, 2.0), ("Slack", 0.2, 0.9), ("Claude", 0.3, 0.8), ("Spotify", 0.1, 0.4)]
            .map { AppUsage(name: $0.0, cpu: $0.1 * day * r(), memGB: $0.2 * (0.7 + 0.3 * r())) }
        return Sample(t: t, pressure: r() < 0.05 * day ? 2 : 1, usedMemGB: 8 + 5 * day + 2 * r(), swapGB: day * 3 * r(),
                      swapoutsPerMin: 0, cpuP: min(1, 0.1 + 0.5 * day * r()), cpuE: 0.1 + 0.3 * r(), load1: 3, thermal: 0,
                      diskFreeGB: 365, diskTotalGB: 494, batteryHealth: 0.88, batteryCycles: 412,
                      netInMB: day * 40 * r(), netOutMB: day * 8 * r(), apps: apps)
    }
    let v = advise(samples, mac: m1Pro)
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("profiler-stats-demo.html")
    _ = try StatsPage.write(samples, mac: m1Pro, verdict: v, pick: v.flatMap { pick($0) }, to: url)
    let html = try String(contentsOf: url, encoding: .utf8)
    #expect(!html.contains("__DATA__") && !html.contains("__META__") && !html.contains("__ECHARTS__"))
    #expect(html.contains("echarts") && html.contains("Google Chrome"))
}
