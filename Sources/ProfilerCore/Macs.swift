/// Geekbench 6 multi-core, approximate. Used to rate the Mac you have now.
// shortcut: hand-kept table, update when Apple ships new chips
public let chipMultiScore: [String: Int] = [
    "Apple M1": 8_300, "Apple M1 Pro": 12_300, "Apple M1 Max": 12_400,
    "Apple M2": 9_700, "Apple M2 Pro": 14_500, "Apple M2 Max": 14_900,
    "Apple M3": 11_800, "Apple M3 Pro": 15_200, "Apple M3 Max": 21_000,
    "Apple M4": 14_731, "Apple M4 Pro": 22_490, "Apple M4 Max": 25_702,
    "Apple M5": 17_073, "Apple M5 Pro": 28_111, "Apple M5 Max": 29_233,
]

public struct MacModel: Equatable {
    public var name: String
    public var chip: String
    public var multi: Int          // Geekbench 6 multi-core
    public var ramGB: [Int]        // available configs, first = base
    public var ssdGB: [Int]
    public var priceUSD: Int       // base config
}

// shortcut: hand-kept lineup (prices from applescoop.org, Nov 2026), update when Apple's lineup changes.
// RAM/SSD options and the M6 scores are not confirmed. M6 uses the M5 score as a lower bound.
public let macLineup: [MacModel] = [
    MacModel(name: "Mac mini", chip: "M6", multi: 17_073, ramGB: [16, 24, 32], ssdGB: [256, 512, 1024, 2048], priceUSD: 899),
    MacModel(name: "MacBook Air 13\"", chip: "M5", multi: 17_073, ramGB: [16, 24, 32], ssdGB: [512, 1024, 2048, 4096], priceUSD: 1_299),
    MacModel(name: "MacBook Air 15\"", chip: "M5", multi: 17_073, ramGB: [16, 24, 32], ssdGB: [512, 1024, 2048, 4096], priceUSD: 1_499),
    MacModel(name: "Mac mini", chip: "M5 Pro", multi: 28_111, ramGB: [24, 48, 64], ssdGB: [512, 1024, 2048, 4096, 8192], priceUSD: 1_699),
    MacModel(name: "MacBook Pro 14\"", chip: "M6", multi: 17_073, ramGB: [16, 24, 32], ssdGB: [1024, 2048, 4096], priceUSD: 1_999),
    MacModel(name: "Mac Studio", chip: "M5 Max", multi: 29_233, ramGB: [36, 48, 64, 128], ssdGB: [512, 1024, 2048, 4096, 8192], priceUSD: 2_499),
    MacModel(name: "MacBook Pro 14\" XDR", chip: "M5 Pro", multi: 28_111, ramGB: [24, 48, 64], ssdGB: [1024, 2048, 4096, 8192], priceUSD: 2_899),
    MacModel(name: "MacBook Pro 16\"", chip: "M5 Pro", multi: 28_111, ramGB: [24, 48, 64], ssdGB: [1024, 2048, 4096, 8192], priceUSD: 2_999),
    MacModel(name: "MacBook Pro 16\" XDR", chip: "M5 Pro", multi: 28_111, ramGB: [24, 48, 64], ssdGB: [1024, 2048, 4096, 8192], priceUSD: 3_399),
]
