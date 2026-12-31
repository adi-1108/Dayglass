import Foundation

/// The numeric planner must match the JSON planner exactly. Synthetic values only:
/// nothing here reads or changes a display.
@main
struct FastPlanChecks {
    static let keys = [
        "brightness", "softwareBrightness", "contrast", "volume", "autoBrightness", "inverted", "mute",
        "suspendImageAdjustments",
    ]

    @MainActor static var compared = 0
    @MainActor static var produced = 0

    @MainActor
    static func same(_ panels: [Panel], _ requested: [Level], _ relative: Bool) throws {
        let fast = try Engine.plan(panels, requested, relative: relative)
        let reference = try Engine.referencePlan(panels, requested, relative: relative)
        let matches =
            fast.count == reference.count
            && zip(fast, reference).allSatisfy {
                $0.id == $1.id && $0.key == $1.key && $0.before == $1.before && $0.value == $1.value
                    && $0.wire == $1.wire
            }
        guard matches else {
            fatalError("Mismatch, relative \(relative)\n\(panels)\n\(requested)\nfast \(fast)\njson \(reference)")
        }
        compared += 1
        produced += fast.count
    }

    @MainActor
    static func equivalence() throws {
        // Every key from every reading, across and beyond the legal range.
        for key in keys + ["power", "", "Brightness", "brightness "] {
            for before in [-1000, -91, -90, -5, 0, 1, 5, 50, 99, 100, 101] {
                let panel = [Panel(id: "1", levels: [Level(key: key, value: before)])]
                for value in [Int.min, -1001, -90, -1, 0, 1, 4, 5, 37, 80, 90, 100, 1001, Int.max] {
                    for relative in [false, true] { try same(panel, [Level(key: key, value: value)], relative) }
                }
            }
        }
        // Every reachable wire value.
        for key in keys {
            for value in -90...100 {
                try same([Panel(id: "7", levels: [Level(key: key, value: 33)])], [Level(key: key, value: value)], false)
            }
        }
        let light = [Level(key: "brightness", value: 40)]
        for id in [
            "", "0", "01", "1", "-1", "+1", "1 ", "1.0", "x", "٣", "4294967295", "4294967296", "9999999999",
            "42949672950",
        ] {
            try same([Panel(id: id, levels: light)], [Level(key: "brightness", value: 60)], false)
        }
        try same([], light, false)
        try same([Panel(id: "1", levels: light)], [], true)

        // Repeated keys, panels and unknown controls, past both fast path limits.
        var random = Seeded(state: 0xDA7)
        let mixed = keys + ["power", "hue"]
        for _ in 0..<4000 {
            let panels = (0..<Int.random(in: 0...5, using: &random)).map { _ in
                Panel(
                    id: ["1", "2", "3", "0", "724042496"].randomElement(using: &random)!,
                    levels: (0..<Int.random(in: 0...9, using: &random)).map { _ in
                        Level(key: mixed.randomElement(using: &random)!, value: .random(in: -110...120, using: &random))
                    })
            }
            let requested = (0..<Int.random(in: 0...10, using: &random)).map { _ in
                Level(key: mixed.randomElement(using: &random)!, value: .random(in: -130...130, using: &random))
            }
            try same(panels, requested, .random(using: &random))
        }
        let all = keys.map { Level(key: $0, value: 20) }
        for count in [16, 17, 40] {
            try same((1...count).map { Panel(id: String($0), levels: all) }, light, true)
        }
        for count in [16, 17, 200] {
            let requested = (0..<count).map { Level(key: keys[$0 % 8], value: $0) }
            try same([Panel(id: "1", levels: all)], requested, false)
        }
    }

    /// Median and p95 microseconds per call, from batches that alternate old and new.
    @MainActor
    static func compare(_ name: String, _ panels: [Panel], _ requested: [Level], relative: Bool) throws {
        let expected = try Engine.referencePlan(panels, requested, relative: relative).count
        func batch(_ calls: Int, _ plan: ([Panel], [Level], Bool) throws -> [Change]) rethrows -> Double {
            let start = DispatchTime.now().uptimeNanoseconds
            for _ in 0..<calls {
                guard try plan(panels, requested, relative).count == expected else { fatalError("Changed answer") }
            }
            return Double(DispatchTime.now().uptimeNanoseconds - start) / Double(calls) / 1000
        }
        var old: [Double] = []
        var new: [Double] = []
        for round in 0..<220 {
            let json = try batch(20) { try Engine.referencePlan($0, $1, relative: $2) }
            let native = try batch(200) { try Engine.plan($0, $1, relative: $2) }
            if round >= 20 {
                old.append(json)
                new.append(native)
            }
        }
        old.sort()
        new.sort()
        print(
            String(
                format: "%@: %d changes | JSON %.2f µs (p95 %.2f) | native %.3f µs (p95 %.3f) | %.0fx",
                name, expected, old[100], old[190], new[100], new[190], old[100] / new[100]))
    }

    @MainActor
    static func main() throws {
        try equivalence()
        print("Equivalent on \(compared) requests, \(produced) changes")
        guard CommandLine.arguments.contains("--time") else { return }
        let levels = keys.map { Level(key: $0, value: $0 == "contrast" ? 0 : 1) }
        let desk = ["1", "2", "724042496"].map { Panel(id: $0, levels: levels) }
        let slider = [Level(key: "brightness", value: 60)]
        let scene = [Level(key: "brightness", value: 65), Level(key: "contrast", value: -5)]
        try compare("Slider, 1 display", [desk[0]], slider, relative: false)
        try compare("Linked relative slider, 3 displays", desk, slider, relative: true)
        try compare("Scene, 3 displays", desk, scene, relative: false)
    }
}

/// SplitMix64, so a failure repeats.
struct Seeded: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
