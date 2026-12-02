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
