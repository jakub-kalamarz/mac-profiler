import Foundation
import Darwin
import IOKit

public struct Sample: Codable, Equatable {
    public var t: Date
    public var pressure: Int          // kern.memorystatus_vm_pressure_level: 1 normal, 2 warn, 4 critical
    public var usedMemGB: Double      // app + wired + compressed, like Activity Monitor's "Memory Used"
    public var swapGB: Double
    public var swapoutsPerMin: Double // pages
    public var cpuP: Double           // 0...1, performance cores busy
    public var cpuE: Double           // 0...1, efficiency cores busy
    public var load1: Double
    public var thermal: Int           // ProcessInfo.ThermalState.rawValue
    public var diskFreeGB: Double
    public var diskTotalGB: Double
    public var batteryHealth: Double? // max / design capacity, nil on desktops
    public var batteryCycles: Int?
    public var netInMB: Double?       // received since the previous sample, all non-loopback interfaces
    public var netOutMB: Double?
    public var apps: [AppUsage]?      // top apps by CPU and by memory
}

public struct AppUsage: Codable, Equatable {
    public var name: String
    public var cpu: Double            // cores busy, 1 = one full core
    public var memGB: Double          // physical footprint, summed over the app's processes

    public init(name: String, cpu: Double, memGB: Double) { self.name = name; self.cpu = cpu; self.memGB = memGB }
}

public struct CurrentMac: Equatable {
    public var chip: String   // "Apple M1 Pro"
    public var ramGB: Int
    public var cores: Int

    public static func detect() -> CurrentMac {
        CurrentMac(chip: sysctlString("machdep.cpu.brand_string") ?? "?",
                   ramGB: (sysctlInt("hw.memsize") ?? 0) >> 30,
                   cores: sysctlInt("hw.ncpu") ?? 0)
    }
}

public final class Sampler {
    private var prevTicks: [(busy: UInt32, total: UInt32)] = []
    private var prevSwapouts: UInt64?
    private var prevTime = Date()
    private var prevNet: (in: UInt32, out: UInt32)?
    private var prevProcCPU: [pid_t: UInt64] = [:]

    public init() { _ = sample() } // first call only sets the baselines for the deltas

    public func sample() -> Sample {
        let now = Date()
        let minutes = max(now.timeIntervalSince(prevTime) / 60, 1e-3)
        prevTime = now

        let gb = 1024.0 * 1024 * 1024
        let vm = vmStats()
        let page = Double(vm_kernel_page_size)
        let appPages = Double(vm.internal_page_count) - Double(vm.purgeable_count)
        let used = (appPages + Double(vm.wire_count) + Double(vm.compressor_page_count)) * page / gb
        let swapouts = vm.swapouts
        let swapRate = prevSwapouts.map { Double(swapouts &- $0) / minutes } ?? 0
        prevSwapouts = swapouts

        var swap = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        sysctlbyname("vm.swapusage", &swap, &size, nil, 0)

        var load = [0.0, 0, 0]
        getloadavg(&load, 3)

        let (p, e) = cpuBusy()
        let disk = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey])
        let battery = batteryInfo()
        let net = netBytes()
        let netDelta = prevNet.map { (Double(net.in &- $0.in) / 1e6, Double(net.out &- $0.out) / 1e6) }
        prevNet = net

        return Sample(t: now,
                      pressure: sysctlInt("kern.memorystatus_vm_pressure_level") ?? 1,
                      usedMemGB: used,
                      swapGB: Double(swap.xsu_used) / gb,
                      swapoutsPerMin: swapRate,
                      cpuP: p, cpuE: e,
                      load1: load[0],
                      thermal: ProcessInfo.processInfo.thermalState.rawValue,
                      diskFreeGB: Double(disk?.volumeAvailableCapacityForImportantUsage ?? 0) / gb,
                      diskTotalGB: Double(disk?.volumeTotalCapacity ?? 0) / gb,
                      batteryHealth: battery?.health,
                      batteryCycles: battery?.cycles,
                      netInMB: netDelta.map { round2($0.0) },
                      netOutMB: netDelta.map { round2($0.1) },
                      apps: topApps(seconds: minutes * 60))
    }

    private func vmStats() -> vm_statistics64 {
        var info = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        _ = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        return info
    }

    /// Busy share of P and E cores since the previous call.
    private func cpuBusy() -> (p: Double, e: Double) {
        var cpuCount: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        guard host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &cpuCount, &info, &infoCount) == KERN_SUCCESS,
              let info else { return (0, 0) }
        defer { vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride)) }

        var ticks: [(busy: UInt32, total: UInt32)] = []
        for i in 0..<Int(cpuCount) {
            let base = i * Int(CPU_STATE_MAX)
            let s = (0..<Int(CPU_STATE_MAX)).map { UInt32(bitPattern: info[base + $0]) }
            let busy = s[Int(CPU_STATE_USER)] &+ s[Int(CPU_STATE_SYSTEM)] &+ s[Int(CPU_STATE_NICE)]
            ticks.append((busy, busy &+ s[Int(CPU_STATE_IDLE)]))
        }
        defer { prevTicks = ticks }
        guard prevTicks.count == ticks.count else { return (0, 0) }

        // shortcut: assumes Apple Silicon numbers E-cores first (true on M1–M5), revisit if P/E split looks wrong
        let eCount = (sysctlInt("hw.nperflevels") ?? 1) > 1 ? (sysctlInt("hw.perflevel1.logicalcpu") ?? 0) : 0
        func share(_ r: Range<Int>) -> Double {
            var b: UInt64 = 0, t: UInt64 = 0
            for i in r { b += UInt64(ticks[i].busy &- prevTicks[i].busy); t += UInt64(ticks[i].total &- prevTicks[i].total) }
            return t == 0 ? 0 : Double(b) / Double(t)
        }
        return (share(eCount..<ticks.count), share(0..<eCount))
    }

    // shortcut: if_data counters are 32-bit, so >4 GB in one minute (~570 Mbit/s sustained) undercounts; switch to NET_RT_IFLIST2 if that matters
    private func netBytes() -> (in: UInt32, out: UInt32) {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0 else { return (0, 0) }
        defer { freeifaddrs(head) }
        var i: UInt32 = 0, o: UInt32 = 0
        for ifa in sequence(first: head, next: { $0?.pointee.ifa_next }).compactMap({ $0?.pointee }) {
            guard ifa.ifa_addr?.pointee.sa_family == UInt8(AF_LINK), !String(cString: ifa.ifa_name).hasPrefix("lo"),
                  let data = ifa.ifa_data?.assumingMemoryBound(to: if_data.self).pointee else { continue }
            i &+= data.ifi_ibytes; o &+= data.ifi_obytes
        }
        return (i, o)
    }

    /// Top 5 apps by CPU and top 5 by memory, processes grouped by their outermost .app bundle.
    // shortcut: only this user's processes are readable (root ones like WindowServer are skipped), fine for "which of my apps"
    private func topApps(seconds: Double) -> [AppUsage] {
        var tb = mach_timebase_info()
        mach_timebase_info(&tb)
        var pids = [pid_t](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 64)
        let n = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size)))
        var byApp: [String: AppUsage] = [:]
        var cpuNow: [pid_t: UInt64] = [:]
        for pid in pids.prefix(max(n, 0)) where pid > 0 {
            var ri = rusage_info_v2()
            let ok = withUnsafeMutablePointer(to: &ri) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V2, $0) }
            } == 0
            guard ok else { continue }
            let t = ri.ri_user_time + ri.ri_system_time // mach time units
            cpuNow[pid] = t
            let cpu = prevProcCPU[pid].flatMap { t >= $0 ? Double(t - $0) * Double(tb.numer) / Double(tb.denom) / 1e9 / seconds : nil } ?? 0
            let name = appName(pid)
            byApp[name, default: AppUsage(name: name, cpu: 0, memGB: 0)].cpu += cpu
            byApp[name, default: AppUsage(name: name, cpu: 0, memGB: 0)].memGB += Double(ri.ri_phys_footprint) / 1_073_741_824
        }
        prevProcCPU = cpuNow
        let all = Array(byApp.values)
        let top = all.sorted { $0.cpu > $1.cpu }.prefix(5) + all.sorted { $0.memGB > $1.memGB }.prefix(5)
        var seen = Set<String>()
        return top.filter { seen.insert($0.name).inserted }.map { AppUsage(name: $0.name, cpu: round2($0.cpu), memGB: round2($0.memGB)) }
    }

    private func appName(_ pid: pid_t) -> String {
        var buf = [CChar](repeating: 0, count: 4096)
        guard proc_pidpath(pid, &buf, UInt32(buf.count)) > 0 else { return "?" }
        let parts = String(cString: buf).split(separator: "/")
        if let app = parts.first(where: { $0.hasSuffix(".app") }) { return String(app.dropLast(4)) }
        return parts.last.map(String.init) ?? "?"
    }

    private func batteryInfo() -> (health: Double?, cycles: Int?)? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        func prop(_ key: String) -> Int? {
            IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Int
        }
        let health = prop("AppleRawMaxCapacity").flatMap { max in prop("DesignCapacity").map { Double(max) / Double($0) } }
        return (health, prop("CycleCount"))
    }
}

func round2(_ x: Double) -> Double { (x * 100).rounded() / 100 }

func sysctlInt(_ name: String) -> Int? {
    var value: Int64 = 0 // zero-filled, so 32-bit values read correctly on little-endian too
    var size = MemoryLayout<Int64>.size
    return sysctlbyname(name, &value, &size, nil, 0) == 0 ? Int(value) : nil
}

func sysctlString(_ name: String) -> String? {
    var size = 0
    guard sysctlbyname(name, nil, &size, nil, 0) == 0 else { return nil }
    var buf = [CChar](repeating: 0, count: size)
    guard sysctlbyname(name, &buf, &size, nil, 0) == 0 else { return nil }
    return String(cString: buf)
}
