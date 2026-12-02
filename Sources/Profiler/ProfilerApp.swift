import SwiftUI
import ServiceManagement
import ProfilerCore

@main
struct ProfilerApp: App {
    @State private var monitor = Monitor()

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

    init() {
        NSApplication.shared.setActivationPolicy(.accessory) // no Dock icon, also when run via `swift run`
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

struct ContentView: View {
    let monitor: Monitor
    private let neededHours = 72.0

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(monitor.mac.chip.replacingOccurrences(of: "Apple ", with: "")).font(.headline)
                Text("\(monitor.mac.ramGB) GB RAM · \(monitor.mac.cores) cores").font(.caption).foregroundStyle(.secondary)
            }

            if let s = monitor.samples.last {
                metrics(s)
            } else {
                Label("First sample in a minute…", systemImage: "hourglass").foregroundStyle(.secondary)
            }

            Divider()
            verdictView
            Divider()

            HStack {
                Toggle("Open at login", isOn: Binding(get: { monitor.launchAtLogin }, set: { monitor.setLaunchAtLogin($0) }))
                    .toggleStyle(.checkbox)
                Spacer()
                Button("Quit") { NSApplication.shared.terminate(nil) }.keyboardShortcut("q")
            }
            .font(.callout)
        }
        .padding()
        .frame(width: 320)
    }

    @ViewBuilder private func metrics(_ s: Sample) -> some View {
        let ram = Double(monitor.mac.ramGB)
        let diskUsed = s.diskTotalGB - s.diskFreeGB
        VStack(alignment: .leading, spacing: 10) {
            bar("Memory", String(format: "%.1f / %.0f GB", s.usedMemGB, ram), value: s.usedMemGB / max(ram, 1),
                tint: [2: .orange, 4: .red][s.pressure] ?? .green)
            bar("Disk", String(format: "%.0f GB free", s.diskFreeGB), value: diskUsed / max(s.diskTotalGB, 1),
                tint: s.diskFreeGB < s.diskTotalGB * 0.1 ? .orange : .accentColor)
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
                row("Pressure", [2: "Warning", 4: "Critical"][s.pressure] ?? "Normal")
                row("Swap", String(format: "%.1f GB", s.swapGB))
                row("CPU P / E", String(format: "%.0f%% / %.0f%%", s.cpuP * 100, s.cpuE * 100))
                if let h = s.batteryHealth { row("Battery", String(format: "%.0f%% health, %d cycles", h * 100, s.batteryCycles ?? 0)) }
            }
            .font(.callout)
            Text("Updated \(s.t, style: .relative) ago").font(.caption2).foregroundStyle(.tertiary)
        }
    }

    @ViewBuilder private var verdictView: some View {
        if let v = monitor.verdict {
            if v.needsNewMac {
                Label("Short on " + v.reasons.map(\.rawValue).joined(separator: ", "), systemImage: "exclamationmark.triangle.fill")
                    .bold().foregroundStyle(.orange)
                Text(v.reasons.map(explain).joined(separator: "\n")).font(.caption).foregroundStyle(.secondary)
                if let p = monitor.pick {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Suggested: \(p.model.name) \(p.model.chip)").bold()
                        Text("\(p.ramGB) GB RAM · \(gb(p.ssdGB)) SSD · from $\(p.model.priceUSD)").foregroundStyle(.secondary)
                    }
                    .font(.callout)
                } else {
                    Text("No model in the lineup meets these needs.").font(.callout)
                }
            } else {
                Label("Your Mac is enough. Keep it.", systemImage: "checkmark.seal.fill").bold().foregroundStyle(.green)
            }
            if v.replaceBattery {
                Label("Battery is worn: replace the battery, not the Mac.", systemImage: "battery.25percent").foregroundStyle(.orange).font(.callout)
            }
        } else {
            let h = hoursCollected(monitor.samples)
            VStack(alignment: .leading, spacing: 4) {
                Text("Learning how you use this Mac").font(.callout.bold())
                ProgressView(value: min(h, neededHours), total: neededHours)
                Text(String(format: "%.0f of %.0f hours collected. Keep the app running.", h, neededHours))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func explain(_ r: Reason) -> String {
        switch r {
        case .ram: "RAM: frequent memory pressure or swapping."
        case .cpu: "CPU: cores often saturated or running hot."
        case .disk: "Disk: under 10% or 20 GB free."
        }
    }

    private func gb(_ n: Int) -> String { n >= 1024 ? "\(n / 1024) TB" : "\(n) GB" }

    private func bar(_ label: String, _ detail: String, value v: Double, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack { Text(label); Spacer(); Text(detail).monospacedDigit().foregroundStyle(.secondary) }.font(.callout)
            ProgressView(value: min(max(v, 0), 1)).tint(tint)
        }
    }

    private func row(_ k: String, _ v: String) -> some View {
        GridRow { Text(k).foregroundStyle(.secondary); Text(v).monospacedDigit() }
    }
}
