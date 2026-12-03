import SwiftUI
import Charts
import ServiceManagement
import ProfilerCore

@main
struct ProfilerApp: App {
    @State private var monitor = Monitor(demo: CommandLine.arguments.contains("--snapshot"))

    init() {
        // `Profiler --snapshot out.png` renders the menu with demo data (for the README) and exits.
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count { snapshot(to: args[i + 1]); exit(0) }
    }

    var body: some Scene {
        MenuBarExtra("Profiler", systemImage: monitor.verdict?.needsNewMac == true ? "exclamationmark.circle" : "gauge.with.dots.needle.33percent") {
            ContentView(monitor: monitor)
        }
        .menuBarExtraStyle(.window)
    }
}

@Observable @MainActor
final class Monitor {
    var samples = Store.loadAndPrune()
    var verdict: Verdict?
    var pick: Pick?
    var launchAtLogin = SMAppService.mainApp.status == .enabled
    let mac = CurrentMac.detect()
    private let sampler = Sampler()

    init(demo: Bool = false) {
        NSApplication.shared.setActivationPolicy(.accessory) // no Dock icon, also when run via `swift run`
        if demo { samples = demoSamples(); evaluate(); return }
        // On by default (the advice needs days of samples), but only once, so turning it off sticks.
        if !UserDefaults.standard.bool(forKey: "loginItemSet") {
            UserDefaults.standard.set(true, forKey: "loginItemSet")
            setLaunchAtLogin(true)
        }
        evaluate()
        Task { [weak self] in
            while true {
                try? await Task.sleep(for: .seconds(60))
                self?.tick()
            }
        }
    }

    func setLaunchAtLogin(_ on: Bool) {
        // only works from the .app bundle
        try? on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    private func tick() {
        let s = sampler.sample()
        Store.append(s)
        samples.append(s)
        evaluate()
    }

    private func evaluate() {
        verdict = advise(samples, mac: mac)
        pick = verdict.flatMap { ProfilerCore.pick($0) }
    }
}

/// 4 days of 5-minute samples around the current reading, with a daily rhythm and regular memory pressure, so the demo shows a verdict.
@MainActor private func demoSamples() -> [Sample] {
    let now = Sampler().sample()
    return (0..<1152).map { i in
        var s = now
        let wave = sin(Double(i) / 9) * 0.5 + sin(Double(i) / 2.3) * 0.15
        s.t = now.t.addingTimeInterval(Double(i - 1151) * 300)
        s.usedMemGB = min(Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824 * 0.97, now.usedMemGB * (0.85 + 0.25 * wave))
        s.cpuP = max(0.05, min(1, 0.35 + 0.25 * wave))
        s.cpuE = 0.28
        s.netInMB = 2.4; s.netOutMB = 0.3
        s.apps = [AppUsage(name: "Google Chrome", cpu: 0.42, memGB: 2.8)]
        if i % 15 == 0 { s.pressure = 2; s.swapGB = 3 }
        return s
    }
}

@MainActor private func snapshot(to path: String) {
    let view = NSHostingView(rootView: ContentView(monitor: Monitor(demo: true)).background(.background))
    view.frame.size = view.fittingSize
    let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
    window.contentView = view
    view.layoutSubtreeIfNeeded()
    guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
    view.cacheDisplay(in: view.bounds, to: rep)
    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
}

struct ContentView: View {
    let monitor: Monitor
    private let neededHours = 72.0

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            if let s = monitor.samples.last {
                rings(s)
                memoryChart
                tiles(s)
            } else {
                Label("First sample in a minute…", systemImage: "hourglass")
                    .frame(maxWidth: .infinity, minHeight: 120).foregroundStyle(.secondary)
            }
            verdictCard
            footer
        }
        .padding(16)
        .frame(width: 340)
    }

    // MARK: sections

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 1) {
                Text(monitor.mac.chip.replacingOccurrences(of: "Apple ", with: ""))
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                Text("\(monitor.mac.ramGB) GB memory · \(monitor.mac.cores) cores").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if let s = monitor.samples.last {
                let live = Date().timeIntervalSince(s.t) < 180
                HStack(spacing: 4) {
                    Circle().fill(live ? .green : .secondary).frame(width: 6, height: 6)
                    if live { Text("Live") } else { Text(s.t, style: .relative) }
                }
                .font(.caption2.weight(.medium)).foregroundStyle(.secondary)
            }
        }
    }

    private func rings(_ s: Sample) -> some View {
        let ram = Double(max(monitor.mac.ramGB, 1))
        let mem = s.usedMemGB / ram, disk = 1 - s.diskFreeGB / max(s.diskTotalGB, 1)
        return HStack {
            Ring(value: mem, label: "Memory", detail: String(format: "%.1f GB", s.usedMemGB),
                 tint: [2: .orange, 4: .red][s.pressure] ?? (mem > 0.85 ? .orange : .blue))
            Spacer()
            Ring(value: s.cpuP, label: "CPU", detail: String(format: "E-cores %.0f%%", s.cpuE * 100),
                 tint: s.cpuP > 0.85 ? .orange : .purple)
            Spacer()
            Ring(value: disk, label: "Disk", detail: String(format: "%.0f GB free", s.diskFreeGB),
                 tint: s.diskFreeGB < s.diskTotalGB * 0.1 ? .orange : .teal)
        }
        .padding(.horizontal, 6)
    }

    @ViewBuilder private var memoryChart: some View {
        let recent = monitor.samples.filter { $0.t > Date().addingTimeInterval(-3 * 3600) }
        if recent.count > 2 {
            let ram = Double(monitor.mac.ramGB)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Memory · last 3 h").font(.caption.weight(.semibold))
                    Spacer()
                    Text(String(format: "peak %.1f GB", recent.map(\.usedMemGB).max() ?? 0)).font(.caption2).foregroundStyle(.secondary)
                }
                Chart {
                    ForEach(recent, id: \.t) { s in
                        AreaMark(x: .value("Time", s.t), y: .value("GB", s.usedMemGB))
                            .foregroundStyle(LinearGradient(colors: [.blue.opacity(0.35), .blue.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                            .interpolationMethod(.monotone)
                        LineMark(x: .value("Time", s.t), y: .value("GB", s.usedMemGB))
                            .foregroundStyle(.blue).lineStyle(StrokeStyle(lineWidth: 1.5)).interpolationMethod(.monotone)
                    }
                    RuleMark(y: .value("RAM", ram))
                        .foregroundStyle(.red.opacity(0.5)).lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                }
                .chartYScale(domain: 0...max(ram, recent.map(\.usedMemGB).max() ?? 0) * 1.05)
                .chartXAxis(.hidden)
                .chartYAxis { AxisMarks(values: [0, ram]) { v in
                    AxisGridLine().foregroundStyle(.quaternary)
                    AxisValueLabel { Text("\(v.as(Double.self).map { Int($0) } ?? 0) GB").font(.system(size: 9)) }
                } }
                .frame(height: 64)
            }
            .card()
        }
    }

    private func tiles(_ s: Sample) -> some View {
        let top = s.apps?.max { $0.cpu < $1.cpu }
        return Grid(horizontalSpacing: 8, verticalSpacing: 8) {
            GridRow {
                Tile(icon: "gauge.with.dots.needle.67percent", label: "Pressure", value: [2: "Warning", 4: "Critical"][s.pressure] ?? "Normal",
                     tint: [2: .orange, 4: .red][s.pressure] ?? .green)
                Tile(icon: "arrow.left.arrow.right", label: "Swap", value: String(format: "%.1f GB", s.swapGB), tint: s.swapGB > 2 ? .orange : .secondary)
            }
            GridRow {
                Tile(icon: "network", label: "Network / min", value: s.netInMB.map { String(format: "↓%.1f ↑%.1f MB", $0, s.netOutMB ?? 0) } ?? "–", tint: .green)
                if let h = s.batteryHealth {
                    Tile(icon: "battery.75percent", label: "Battery", value: String(format: "%.0f%% · %d cyc", h * 100, s.batteryCycles ?? 0), tint: h < 0.8 ? .orange : .green)
                } else {
                    Tile(icon: "bolt.fill", label: "Busiest app", value: top?.name ?? "–", tint: .purple)
                }
            }
            if s.batteryHealth != nil, let top {
                GridRow {
                    Tile(icon: "bolt.fill", label: "Busiest app now", value: "\(top.name) · \(Int(top.cpu * 100))%", tint: .purple)
                        .gridCellColumns(2)
                }
            }
        }
    }

    @ViewBuilder private var verdictCard: some View {
        if let v = monitor.verdict {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    IconTile(symbol: v.needsNewMac ? "exclamationmark" : "checkmark", colors: v.needsNewMac ? [.orange, .red] : [.green, .mint])
                    VStack(alignment: .leading, spacing: 1) {
                        Text(v.needsNewMac ? "Short on " + v.reasons.map(\.rawValue).joined(separator: ", ") : "Your Mac is enough")
                            .font(.headline)
                        Text(v.needsNewMac ? v.reasons.map(explain).joined(separator: " ") : "No sustained shortage. Keep it.")
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                if v.needsNewMac {
                    if let p = monitor.pick {
                        HStack {
                            VStack(alignment: .leading, spacing: 1) {
                                Text("\(p.model.name) \(p.model.chip)").font(.callout.weight(.semibold))
                                Text("\(p.ramGB) GB · \(p.ssdLabel) · from $\(p.model.priceUSD)").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Link(destination: p.amazonURL) { Label("Amazon", systemImage: "cart").font(.caption.weight(.semibold)) }
                                .buttonStyle(.borderedProminent).controlSize(.small)
                        }
                        .padding(10)
                        .background(.background.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
                    } else {
                        Text("No model in the lineup meets these needs.").font(.caption)
                    }
                }
                if v.replaceBattery {
                    Label("Battery is worn: replace the battery, not the Mac.", systemImage: "battery.25percent")
                        .font(.caption).foregroundStyle(.orange)
                }
            }
            .card()
        } else {
            let h = hoursCollected(monitor.samples)
            HStack(spacing: 12) {
                IconTile(symbol: "sparkles", colors: [.blue, .indigo])
                VStack(alignment: .leading, spacing: 5) {
                    Text("Learning how you use this Mac").font(.callout.weight(.semibold))
                    GradientBar(value: h / neededHours)
                    Text(String(format: "%.0f of %.0f hours · keep Profiler running", h, neededHours))
                        .font(.caption2).foregroundStyle(.secondary).monospacedDigit()
                }
            }
            .card()
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Toggle("Open at login", isOn: Binding(get: { monitor.launchAtLogin }, set: { monitor.setLaunchAtLogin($0) }))
                .toggleStyle(.checkbox).font(.caption)
            Spacer()
            Button {
                if let url = try? StatsPage.write(monitor.samples, mac: monitor.mac, verdict: monitor.verdict, pick: monitor.pick) { NSWorkspace.shared.open(url) }
            } label: { Label("Stats", systemImage: "chart.xyaxis.line") }
                .buttonStyle(.borderedProminent)
            Button("Quit") { NSApplication.shared.terminate(nil) }.keyboardShortcut("q")
        }
        .controlSize(.small)
    }

    private func explain(_ r: Reason) -> String {
        switch r {
        case .ram: "Frequent memory pressure or swapping."
        case .cpu: "Cores often saturated or running hot."
        case .disk: "Under 10% or 20 GB of disk free."
        }
    }
}

// MARK: components

private extension View {
    func card() -> some View {
        padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// Drawn by hand: AppKit-backed gauges and progress bars drop their tint when the window isn't key.
private struct Ring: View {
    let value: Double, label: String, detail: String, tint: Color
    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                Circle().stroke(.quaternary, lineWidth: 7)
                Circle().trim(from: 0, to: min(max(value, 0), 1))
                    .stroke(tint.gradient, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text("\(Int((value * 100).rounded()))%")
                    .font(.system(size: 15, weight: .semibold, design: .rounded)).monospacedDigit()
            }
            .frame(width: 62, height: 62)
            VStack(spacing: 0) {
                Text(label).font(.caption.weight(.semibold))
                Text(detail).font(.caption2).foregroundStyle(.secondary).monospacedDigit()
            }
        }
    }
}

private struct Tile: View {
    let icon: String, label: String, value: String, tint: Color
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 12, weight: .semibold)).foregroundStyle(tint).frame(width: 16)
            VStack(alignment: .leading, spacing: 0) {
                Text(label).font(.caption2).foregroundStyle(.secondary)
                Text(value).font(.caption.weight(.medium)).monospacedDigit().lineLimit(1).truncationMode(.tail)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

private struct IconTile: View {
    let symbol: String, colors: [Color]
    var body: some View {
        Image(systemName: symbol).font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
            .frame(width: 34, height: 34)
            .background(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

private struct GradientBar: View {
    let value: Double
    var body: some View {
        Capsule().fill(.quaternary).frame(height: 6).overlay(alignment: .leading) {
            GeometryReader { g in
                Capsule().fill(LinearGradient(colors: [.blue, .purple], startPoint: .leading, endPoint: .trailing))
                    .frame(width: g.size.width * min(max(value, 0), 1))
            }
        }
    }
}
