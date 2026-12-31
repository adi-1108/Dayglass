import Foundation

struct Device: Codable, Identifiable, Equatable { let id, uid, name: String }
struct Level: Codable, Equatable {
    let key: String
    var value: Int
}
struct Reading: Encodable { let key, text: String }
struct Panel: Encodable {
    let id: String
    let levels: [Level]
}
struct Change: Decodable {
    let id, key: String
    let before, value: Int
    let wire: String
}
struct Request: Encodable {
    let panels: [Panel]
    let requested: [Level]
    let relative: Bool
}
struct Scene: Codable, Identifiable, Equatable {
    let id, name: String
    let phase: Int
    let levels: [Level]
    var brightness: Int? { levels.first { $0.key == "brightness" }?.value }
}
struct Mode: Codable, Identifiable, Equatable {
    let number: Int
    let size, rate: String
    let retina, preferred: Bool
    let depth: String
    var id: Int { number }
    var resolution: String { size.replacingOccurrences(of: "x", with: " × ") }
    var title: String {
        [resolution, retina ? "HiDPI" : "", rate, depth].filter { !$0.isEmpty }.joined(separator: "  ·  ")
    }
}
struct Playback: Encodable {
    let current: Int
    let choices: [Mode]
}
struct RateMatch: Decodable {
    let number: Int
    let fps, rate: String
}

struct Rule: Codable, Identifiable, Equatable {
    var id = UUID().uuidString
    var sceneID, uid: String
    var minute: Int
    var days: [Int]
    var enabled = true
    var time: String {
        Calendar.current.date(from: DateComponents(hour: minute / 60, minute: minute % 60))?
            .formatted(date: .omitted, time: .shortened) ?? "—"
    }
    var repeatText: String {
        let days = days.sorted()
        if days == Array(0...6) { return "Every day" }
        if days == [1, 2, 3, 4, 5] { return "Weekdays" }
        if days == [0, 6] { return "Weekends" }
        let names = Calendar.current.shortWeekdaySymbols
        return days.filter { names.indices.contains($0) }.map { names[$0] }.joined(separator: ", ")
    }
}
struct ClockInput: Encodable {
    let day, minute: Int
    let rules: [Rule]
}
struct Occurrence: Decodable {
    let id: String
    let after: Int
}
struct EngineError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// All Blood calls are on the registered application thread. The native
/// renderer and the transport never interpret a user level as a wire value.
@MainActor
enum Engine {
    static func call<T: Decodable>(_ operation: UInt64, _ data: Data = Data()) throws -> T {
        var capacity = operation == 3 ? max(4096, 3 * data.count) : 1024
        while capacity <= 4 * 1024 * 1024 {
            var buffer = [UInt8](repeating: 0, count: capacity)
            let count = data.withUnsafeBytes {
                dg_process(operation, $0.bindMemory(to: UInt8.self).baseAddress, $0.count, &buffer, capacity)
            }
            guard blood_last_trap_code() == 0, count > 0 else { break }
            if count <= capacity {
                return try JSONDecoder().decode(T.self, from: Data(buffer.prefix(Int(count))))
            }
            capacity = Int(count)
        }
        throw EngineError(message: "Dayglass couldn’t interpret this display data. Try refreshing.")
    }

    static func levels(_ raw: [String: String]) throws -> [Level] {
        let readings = raw.compactMap { key, value -> Reading? in
            guard value.utf8.count < 32 else { return nil }
            return Reading(key: key, text: value)
        }
        return try call(1, JSONEncoder().encode(readings))
    }

    /// Slider and scene changes take the numeric Blood path. Only requests beyond
    /// its fixed limits, far above any real desk, use the JSON reference.
    static func plan(_ panels: [Panel], _ requested: [Level], relative: Bool) throws -> [Change] {
        let wanted = requested.reduce(0) { $0 + (keyCode($1.key) == nil ? 0 : 1) }
        var rows = 0
        for panel in panels where concrete(panel.id) {
            for level in panel.levels where keyCode(level.key) != nil { rows += 1 }
        }
        guard wanted > 0, rows > 0 else { return [] }
        guard wanted <= 16, rows <= 128 else { return try referencePlan(panels, requested, relative: relative) }

        // One block of at most 6.25 KB: rows, results, then the request.
        let width = rows * 3
        return try withUnsafeTemporaryAllocation(of: Int64.self, capacity: width * 2 + wanted * 2) { words in
            words.initialize(repeating: 0)
            var next = 0
            for (index, panel) in panels.enumerated() where concrete(panel.id) {
                for level in panel.levels {
                    guard let code = keyCode(level.key) else { continue }
                    words[next] = Int64(index)
                    words[next + 1] = code
                    words[next + 2] = Int64(level.value)
                    next += 3
                }
            }
            next = width * 2
            for level in requested {
                guard let code = keyCode(level.key) else { continue }
                words[next] = code
                words[next + 1] = Int64(level.value)
                next += 2
            }
            guard let base = words.baseAddress else { return [] }
            let count = dg_plan(base, width, base + width * 2, wanted * 2, relative, base + width, width)
            guard blood_last_trap_code() == 0, count <= UInt64(rows) else {
                throw EngineError(message: "Dayglass couldn’t interpret this display data. Try refreshing.")
            }
            return (0..<Int(count)).map { index in
                let result = width + index * 3
                let row = Int(words[result]) * 3
                return Change(
                    id: panels[Int(words[row])].id, key: keyNames[Int(words[row + 1])],
                    before: Int(words[row + 2]), value: Int(words[result + 1]),
                    wire: withUnsafeBytes(of: words[result + 2].littleEndian) {
                        String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self)
                    })
            }
        }
    }

    /// The original JSON operation: the oracle for the fast path and its fallback.
    static func referencePlan(_ panels: [Panel], _ requested: [Level], relative: Bool) throws -> [Change] {
        let request = Request(panels: panels, requested: requested, relative: relative)
        return try call(2, JSONEncoder().encode(request))
    }

    /// Positions are the key codes in Core/fast_plan.blood.
    private static let keyNames = [
        "brightness", "softwareBrightness", "contrast", "volume",
        "autoBrightness", "inverted", "mute", "suspendImageAdjustments",
    ]

    private static func keyCode(_ key: String) -> Int64? {
        switch key {
        case "brightness": 0
        case "softwareBrightness": 1
        case "contrast": 2
        case "volume": 3
        case "autoBrightness": 4
        case "inverted": 5
        case "mute": 6
        case "suspendImageAdjustments": 7
        default: nil
        }
    }

    /// Same rule as valid_id in Blood: a canonical, nonzero 32-bit decimal.
    private static func concrete(_ id: String) -> Bool {
        guard let first = id.utf8.first, first != 0x30, id.utf8.count <= 10 else { return false }
        return id.utf8.allSatisfy { $0 >= 0x30 && $0 <= 0x39 } && UInt32(id) != nil
    }

    static func upcoming(_ rules: [Rule], now: Date) throws -> [Occurrence] {
        let calendar = Calendar.current
        let clock = ClockInput(
            day: calendar.component(.weekday, from: now) - 1,
            minute: calendar.component(.hour, from: now) * 60 + calendar.component(.minute, from: now),
            rules: rules)
        return try call(4, JSONEncoder().encode(clock))
    }
}

/// Display copy for modes. Every field except the number and size can be
/// missing, so each label has a readable fallback.
enum ModeText {
    static let names = [
        "7680x4320": "8K", "6016x3384": "6K", "5120x2880": "5K", "3840x2160": "4K", "3440x1440": "Ultrawide",
        "2560x1440": "1440p", "1920x1080": "1080p", "1280x720": "720p",
    ]
    static func scale(_ mode: Mode) -> String { mode.retina ? "HiDPI" : "1×" }
    static func depth(_ mode: Mode) -> String { mode.depth.replacingOccurrences(of: "bpc", with: "-bit") }
    static func rate(_ rate: String) -> String {
        if rate.isEmpty { return "Rate not reported" }
        return rate.hasSuffix("Hz") ? "\(rate.dropLast(2)) Hz" : rate
    }
    static func detail(_ mode: Mode) -> String {
        [scale(mode), rate(mode.rate), depth(mode)].filter { !$0.isEmpty }.joined(separator: " · ")
    }
    static func resolution(_ size: String) -> String { size.replacingOccurrences(of: "x", with: " × ") }
    /// Adaptive modes first, then fixed rates from high to low, unknown last.
    static func order(_ rate: String) -> Double {
        if rate == "ProMotion" { return .greatestFiniteMagnitude }
        return rate.hasSuffix("Hz") ? Double(rate.dropLast(2)) ?? -1 : -1
    }
    static func dimensions(_ size: String) -> (width: Int, height: Int) {
        let parts = size.split(separator: "x").compactMap { Int($0) }
        return parts.count == 2 ? (parts[0], parts[1]) : (0, 0)
    }
}

/// Build this index once per display refresh, never on slider events. Scaling
/// shortcuts keep refresh, bit depth and pixel density unchanged.
struct ModeShortcuts {
    var largerText: Mode?
    var moreSpace: Mode?
    var refresh = [Mode]()
    var profiles = [String]()

    init() {}

    init(_ screen: Screen) {
        let names = screen.presets
        var seenNames = Set<String>()
        for token in ["XDR Display", "BT.709", "sRGB", "HDR Video", "P3-D65"] {
            if let name = names.first(where: { $0.localizedCaseInsensitiveContains(token) }),
                seenNames.insert(name).inserted
            {
                profiles.append(name)
            }
        }
        if profiles.isEmpty { profiles = Array(names.prefix(3)) }
        guard let current = screen.mode else { return }
        let size = ModeText.dimensions(current.size)
        var seen = Set([current.rate])
        refresh = [current]
        var smaller = 0
        var larger = Int.max
        for mode in screen.modes where mode.retina == current.retina && mode.depth == current.depth {
            if mode.size == current.size {
                if ModeText.order(mode.rate) > 0, seen.insert(mode.rate).inserted { refresh.append(mode) }
            } else if current.rate == mode.rate && ModeText.order(mode.rate) > 0 {
                let next = ModeText.dimensions(mode.size)
                if next.width < size.width && next.height < size.height && next.width > smaller {
                    largerText = mode
                    smaller = next.width
                } else if next.width > size.width && next.height > size.height && next.width < larger {
                    moreSpace = mode
                    larger = next.width
                }
            }
        }
        refresh.sort { ModeText.order($0.rate) > ModeText.order($1.rate) }
    }
}

struct Screen: Identifiable {
    let device: Device
    var raw: [String: String]
    var levels: [Level]
    var modes: [Mode]
    var rates: [RateMatch] = []
    var shortcuts = ModeShortcuts()
    var id: String { device.id }
    var name: String { device.name }
    var uid: String { device.uid }
    var stable: Bool { UUID(uuidString: uid) != nil }
    var panel: Panel { Panel(id: id, levels: levels) }
    var mode: Mode? { modes.first { String($0.number) == raw["displayModeNumber"] } }
    var presets: [String] { (raw["xdrPresetList"] ?? "").components(separatedBy: .newlines).filter { !$0.isEmpty } }
    func level(_ key: String) -> Int? { levels.first { $0.key == key }?.value }
    var picture: [Level] { levels.filter { ["brightness", "contrast", "softwareBrightness"].contains($0.key) } }
}

struct Library: Codable {
    var scenes: [Scene] = []
    var rules: [Rule] = []
    var favorites: [String: [String]] = [:]
    var pinned: String?

    static var file: URL {
        URL.applicationSupportDirectory.appending(path: "Dayglass/Library.json")
    }

    func save(to file: URL) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: file, options: .atomic)
    }
}
