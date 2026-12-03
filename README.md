# Mac Profiler

A tiny menu bar app that watches how you actually use your Mac and tells you whether you need a new one, and if so, which.

<img src="docs/screenshot.png" width="320" alt="Profiler menu showing memory and disk bars and a 'Short on RAM' verdict">

It samples memory pressure, swap, P/E core load, thermals, disk space and battery health once a minute. After 3 days it gives a verdict:

- **Your Mac is enough** – keep it.
- **Short on RAM / CPU / Disk** – with the cheapest current Mac that covers what you were missing.
- **Battery is worn** – replace the battery, not the Mac.

## Stats

**Stats** in the menu opens a report in your browser: health rings for memory, CPU, disk and battery, synced zoomable timelines of memory (with memory-pressure bands), CPU cores and network traffic, a weekly rhythm heatmap, the hungriest apps, where your memory goes, and auto-picked highlights. Ranges: 24 h, 7 days, 30 days. Light and dark mode.

<img src="docs/stats.png" alt="Stats report: health rings, memory/CPU/network timelines, weekly heatmap, top apps and memory treemap">

## Privacy

No network, no telemetry. Samples stay in `~/Library/Application Support/Profiler/samples.jsonl` (last 30 days). The stats report is a single local HTML file with the data and charting library embedded, so it makes no network requests.

## Install

Requires macOS 14+ on Apple silicon and Swift 5.10+ (Xcode or Command Line Tools).

```sh
git clone https://github.com/jakub-kalamarz/mac-profiler.git
cd mac-profiler
./bundle.sh && open Profiler.app
```

Move `Profiler.app` to `/Applications` if you like. It opens at login by default (toggle in the menu).

## How it decides

Thresholds live at the top of [`Sources/ProfilerCore/Advisor.swift`](Sources/ProfilerCore/Advisor.swift):

| Need | Triggered when |
|------|----------------|
| RAM  | memory pressure ≥ warning in >5% of samples, swap > 2 GB in >10%, or p95 swap-outs > 1000 pages/min |
| CPU  | p95 P-core load > 85%, load above core count in >10% of samples, or serious thermal state in >2% |
| Disk | under 10% or 20 GB free |

The Mac lineup and Geekbench scores are a hand-kept table in [`Macs.swift`](Sources/ProfilerCore/Macs.swift). Prices are US base prices. PRs welcome when Apple ships something new.

## Development

```sh
swift test
swift run Profiler
swift run Profiler --snapshot docs/screenshot.png  # re-render the README screenshot (demo data)
```

## License

MIT. Bundles [Apache ECharts](https://echarts.apache.org) 5.5.1 (Apache 2.0) for the stats report.
