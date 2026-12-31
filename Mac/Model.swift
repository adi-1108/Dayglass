import AppKit
import SwiftUI

enum Page: String, CaseIterable {
    case controls = "Overview"
    case modes = "Modes"
    case scenes = "Scenes"
    case schedule = "Schedule"
    var symbol: String {
        switch self {
        case .controls: "rectangle.split.2x2"
        case .modes: "rectangle.on.rectangle"
        case .scenes: "square.grid.2x2"
        case .schedule: "clock"
        }
    }
}

struct Trial {
    let device: Device
    let key, original, proposed: String
    let deadline: Date
}

@MainActor final class Model: ObservableObject {
    let api: Transport
    private let file: URL?
    private var fileReadable = true
    private var factory: [Scene] = []
    @Published private(set) var library = Library()
    @Published private(set) var screens: [Screen] = []
    @Published private(set) var loading = false
    @Published private(set) var connected = false
    private var windowOpen = true
    @Published var page = Page.controls
    @Published var selectedID = ""
    @Published var linked = false
    @Published var issue: String?
    @Published private(set) var lastRead: Date?
    @Published private(set) var trial: Trial?
    @Published private(set) var switching = false
    @Published private(set) var upcoming: [Occurrence] = []
    @Published private(set) var canUndo = false
    @Published var addingScene = false
    @Published var editingRule: Rule?
    private var version = 0
    private var refreshTask: Task<Void, Never>?
    private var previous: [String: [String: Int]] = [:]
    private var gesture = ""
    private var lastEdit = Date.distantPast
    private var queued: [String: (Device, Change)] = [:]
    private var drain: Task<Void, Never>?
    private var timer: Timer?
    private var fired: [String: Date] = [:]
    private var previewTimer: Task<Void, Never>?

    var selected: Screen? { screens.first { $0.id == selectedID } ?? screens.first }
    var scenes: [Scene] { factory + library.scenes }
    var quickScenes: [Scene] {
        guard let id = library.pinned, let pinned = library.scenes.first(where: { $0.id == id }) else { return factory }
        return factory + [pinned]
    }
    var hasFilters: Bool {
        targets.contains { screen in Self.filters.contains { (screen.level($0) ?? 0) != 0 } }
    }
    var busy: Bool { switching || trial != nil }
    var targets: [Screen] { linked ? screens : selected.map { [$0] } ?? [] }
    var canAdjust: Bool { !busy && connected && selected != nil }

    init(api: Transport, file: URL? = Library.file) {
        self.api = api
        self.file = file
        do {
            factory = try Engine.call(0)
            if let file, FileManager.default.fileExists(atPath: file.path) {
                library = try JSONDecoder().decode(Library.self, from: Data(contentsOf: file))
            }
        } catch {
            fileReadable = false
            issue = "Couldn’t load scenes. Your saved file is untouched. " + error.localizedDescription
        }
    }

    var writesPending: Bool { drain != nil }
    var didWrite: (() -> Void)?
    var runsSchedule = true
    var previewActive: (() -> Bool)?

    func reloadLibrary() {
        guard let file else { return }
        do {
            library = try JSONDecoder().decode(Library.self, from: Data(contentsOf: file))
            fileReadable = true
            armTimer()
        } catch { issue = error.localizedDescription }
    }

    func start() {
        if windowOpen || library.rules.contains(where: \.enabled) { refresh() }
        armTimer()
    }

    func setWindowOpen(_ open: Bool) {
        windowOpen = open
        if !open {
            refreshTask?.cancel()
            page = .controls
            for i in screens.indices {
                screens[i].modes = []
                screens[i].rates = []
                screens[i].shortcuts = ModeShortcuts()
                screens[i].raw = [:]
            }
        }
    }

    func refreshForMenu(full: Bool = false) {
        guard drain == nil, !busy else { return }
        do { try loadScreens(pictureOnly: !full && windowOpen && connected) } catch {
            connected = false
            issue = error.localizedDescription
        }
    }

    func displaysChanged() {
        if busy { return }
        // Drop queued writes before a display ID can be reused on reconnect.
        version += 1
        connected = false
        loading = false
        queued.removeAll()
        refresh(after: .milliseconds(600))
    }

    func refresh(after delay: Duration = .zero, pictureOnly: Bool = false) {
        refreshTask?.cancel()
        refreshTask = Task {
            do {
                if delay != .zero { try await Task.sleep(for: delay) }
                guard !busy, drain == nil else { return }
                try loadScreens(pictureOnly: pictureOnly)
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                connected = false
                issue = error.localizedDescription
            }
        }
    }

    private func devices() throws -> [Device] {
        let devices = try api.devices()
        guard !devices.isEmpty else { throw EngineError(message: "macOS reported no connected displays.") }
        return devices
    }

    func loadScreens(pictureOnly: Bool = false) throws {
        version += 1
        let ticket = version
        loading = true
        defer { if ticket == version { loading = false } }
        let displays = try devices()
        var result: [Screen] = []
        for device in displays {
            try Task.checkCancellation()
            let existing = pictureOnly ? screens.first(where: { $0.id == device.id && $0.uid == device.uid }) : nil
            var raw = values(for: device.id, cached: existing?.raw)
            try Task.checkCancellation()
            guard ticket == version else { return }
            let list = raw.removeValue(forKey: "displayModeList")
            let levels = try Engine.levels(raw)
            if var existing {
                existing.raw = raw
                existing.levels = levels
                result.append(existing)
                continue
            }
            let modes: [Mode] = try list.map { try Engine.call(3, Data($0.utf8)) } ?? []
            var screen = Screen(device: device, raw: raw, levels: levels, modes: modes)
            if let current = screen.mode?.number {
                let input = Playback(current: current, choices: modes)
                screen.rates = try Engine.call(6, JSONEncoder().encode(input))
            }
            screen.shortcuts = ModeShortcuts(screen)
            result.append(screen)
        }
        guard ticket == version else { return }
        let topologyChanged = screens.map(\.device) != result.map(\.device)
        if topologyChanged
            || (canUndo
                && zip(screens, result).contains { before, after in
                    guard let edited = previous[before.id] else { return false }
                    return edited.keys.contains { before.level($0) != after.level($0) }
                })
        {
            previous = [:]
            canUndo = false
            gesture = ""
            if topologyChanged { linked = false }
        }
        screens = result
        selectedID = selected?.id ?? ""
        if !connected && fileReadable { issue = nil }
        connected = true
        lastRead = Date()
    }

    private func values(for id: String, cached: [String: String]?) -> [String: String] {
        var keys = [
            "brightness", "brightnessMethod", "softwareBrightness", "contrast", "inverted", "suspendImageAdjustments",
            "autoBrightness",
        ]
        if windowOpen {
            keys.append("brightnessNits")
            if cached == nil {
                keys += ["resolution", "refreshRate", "hiDPI", "xdrPreset"]
                keys += ["displayModeList", "displayModeNumber", "xdrPresetList"]
            }
        }
        var result = cached ?? [:]
        for key in keys {
            result[key] = try? api.read(key, display: id)
        }
        return result
    }

    func adjust(_ key: String, _ value: Int, relative: Bool = false) {
        apply([Level(key: key, value: value)], to: targets, group: key, relative: relative)
    }

    private static let filters = ["softwareBrightness", "contrast", "inverted", "suspendImageAdjustments"]
    func resetFilters() { apply(Self.filters.map { Level(key: $0, value: 0) }, to: targets) }

    func applyScene(_ scene: Scene) { apply(scene.levels, to: targets) }

    private func apply(
        _ levels: [Level], to screens: [Screen], group: String = "", relative: Bool = false, remember: Bool = true
    ) {
        guard canAdjust else { return }
        do {
            let changes = try Engine.plan(screens.map(\.panel), levels, relative: relative)
            guard !changes.isEmpty else { return }
            if remember {
                let identity = group + screens.map(\.id).joined(separator: ",")
                if group.isEmpty || gesture != identity || Date().timeIntervalSince(lastEdit) > 0.75 {
                    previous = [:]
                }
                gesture = identity
                lastEdit = Date()
            }
            version += 1
            loading = false
            refreshTask?.cancel()
            issue = nil
            for change in changes {
                guard let device = screens.first(where: { $0.id == change.id })?.device else { continue }
                if remember && previous[device.id]?[change.key] == nil {
                    previous[device.id, default: [:]][change.key] = change.before
                }
                update(device.id, change.key, change.value)
                let slot = device.id + "/" + change.key
                if let pending = queued[slot] {
                    let merged = Change(
                        id: device.id, key: change.key, before: pending.1.before, value: change.value, wire: change.wire
                    )
                    queued[slot] = (device, merged)
                } else {
                    queued[slot] = (device, change)
                }
            }
            canUndo = !previous.isEmpty
            if drain == nil { drain = Task { await sendChanges() } }
        } catch { issue = error.localizedDescription }
    }

    private func update(_ id: String, _ key: String, _ value: Int) {
        if let i = screens.firstIndex(where: { $0.id == id }),
            let j = screens[i].levels.firstIndex(where: { $0.key == key })
        {
            screens[i].levels[j].value = value
        }
    }

    /// At most one in-flight batch. Each control has one replaceable pending
    /// value, so a long drag never forms a backlog of stale hardware writes.
    private func sendChanges() async {
        while !queued.isEmpty {
            let batch = queued
            queued.removeAll(keepingCapacity: true)
            for (slot, pair) in batch.sorted(by: { $0.key < $1.key }) {
                let (device, change) = pair
                guard connected, screens.contains(where: { $0.id == device.id && $0.uid == device.uid }) else {
                    continue
                }
                do {
                    try api.write(change.key, value: change.wire, display: change.id)
                } catch {
                    if let next = queued[slot] {
                        queued[slot] = (
                            device,
                            Change(
                                id: change.id, key: change.key, before: change.before, value: next.1.value,
                                wire: next.1.wire)
                        )
                    } else {
                        update(device.id, change.key, change.before)
                    }
                    issue = "\(device.name) · \(change.key) — \(error.localizedDescription)"
                }
            }
            // Bound the send frequency even if a reply beats the next drag event.
            try? await Task.sleep(for: .milliseconds(32))
        }
        drain = nil
        didWrite?()
        refresh(after: .milliseconds(420), pictureOnly: connected)
    }

    func flush() async { await drain?.value }

    func undo() {
        guard canUndo, canAdjust else { return }
        let old = previous
        previous = [:]
        canUndo = false
        gesture = ""
        for screen in screens {
            guard let values = old[screen.id] else { continue }
            apply(values.map { Level(key: $0.key, value: $0.value) }, to: [screen], remember: false)
        }
    }
}

extension Model {
    @discardableResult private func edit(_ body: (inout Library) -> Void) -> Bool {
        guard fileReadable else {
            issue = "Storage is unavailable. The existing library has been preserved."
            return false
        }
        var next = library
        body(&next)
        do {
            if let file { try next.save(to: file) }
            library = next
            armTimer()
            api.libraryChanged()
            issue = nil
            return true
        } catch {
            issue = "Couldn’t save changes. " + error.localizedDescription
            return false
        }
    }

    @discardableResult func saveScene(_ title: String, pin: Bool = true) -> Bool {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let screen = selected, !name.isEmpty, !screen.picture.isEmpty else { return false }
        let phase = min(3, max(0, (99 - (screen.level("brightness") ?? 50)) / 25))
        let scene = Scene(id: UUID().uuidString, name: String(name.prefix(36)), phase: phase, levels: screen.picture)
        return edit {
            $0.scenes.append(scene)
            if pin { $0.pinned = scene.id }
        }
    }

    func togglePin(_ scene: Scene) {
        guard library.scenes.contains(scene) else { return }
        edit { $0.pinned = $0.pinned == scene.id ? nil : scene.id }
    }

    func removeScene(_ scene: Scene) {
        guard !library.rules.contains(where: { $0.sceneID == scene.id }) else {
            issue = "Remove schedules using this scene first."
            return
        }
        edit {
            $0.scenes.removeAll { $0.id == scene.id }
            if $0.pinned == scene.id { $0.pinned = nil }
        }
    }

    func toggleFavorite(_ mode: Mode, screen: Screen) {
        guard screen.stable else { return }
        edit { data in
            var favorites = data.favorites[screen.uid, default: []]
            if favorites.contains(mode.title) {
                favorites.removeAll { $0 == mode.title }
            } else {
                favorites.append(mode.title)
            }
            data.favorites[screen.uid] = favorites
        }
    }

    @discardableResult func saveRule(_ rule: Rule) -> Bool {
        guard !rule.days.isEmpty, (0..<1440).contains(rule.minute), scenes.contains(where: { $0.id == rule.sceneID })
        else { return false }
        if rule.enabled
            && library.rules.contains(where: {
                $0.id != rule.id && $0.enabled && $0.minute == rule.minute && $0.uid == rule.uid
                    && !Set($0.days).isDisjoint(with: rule.days)
            })
        {
            issue = "That display already has a scene scheduled for this time."
            return false
        }
        return edit { data in
            data.rules.removeAll { $0.id == rule.id }
            data.rules.append(rule)
            data.rules.sort { $0.minute < $1.minute }
        }
    }

    func removeRule(_ rule: Rule) { edit { $0.rules.removeAll { $0.id == rule.id } } }

    func armTimer() {
        timer?.invalidate()
        timer = nil
        upcoming = (try? Engine.upcoming(library.rules, now: Date())) ?? []
        guard !upcoming.isEmpty, file != nil else { return }
        let nextMinute = Date(timeIntervalSince1970: (floor(Date().timeIntervalSince1970 / 60) + 1) * 60)
        let timer = Timer(fire: nextMinute, interval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick(Date()) }
        }
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func tick(_ now: Date) {
        guard previewActive?() != true else { return }
        do {
            upcoming = try Engine.upcoming(library.rules, now: now)
            guard upcoming.contains(where: { $0.after == 0 }), !busy, drain == nil else { return }
            guard runsSchedule else { return }
            if file != nil {
                try loadScreens(pictureOnly: connected)
            }
            for item in upcoming where item.after == 0 {
                guard let rule = library.rules.first(where: { $0.id == item.id }),
                    fired[item.id].map({ !Calendar.current.isDate($0, equalTo: now, toGranularity: .minute) }) ?? true,
                    let scene = scenes.first(where: { $0.id == rule.sceneID }),
                    let target = screens.first(where: { $0.stable && $0.uid == rule.uid })
                else { continue }
                fired[item.id] = now
                apply(scene.levels, to: [target])
            }
        } catch { issue = error.localizedDescription }
    }
}

extension Model {
    /// Re-read both the target and available options at the moment of the
    /// change. A mode number is only meaningful on the original display.
    func preview(_ key: String, _ value: String) async {
        guard canAdjust, let screen = selected, screen.stable,
            key == "displayModeNumber" || key == "xdrPreset"
        else { return }
        switching = true
        defer { switching = false }
        await flush()
        refreshTask?.cancel()
        issue = nil
        do {
            guard let target = try devices().first(where: { $0.uid == screen.uid && $0.id == screen.id }) else {
                throw EngineError(message: "The display changed. Refresh and try again.")
            }
            let original = try api.read(key, display: target.id)
            guard original != value else { return }
            if key == "displayModeNumber" {
                let list = try api.read("displayModeList", display: target.id)
                let live: [Mode] = try Engine.call(3, Data(list.utf8))
                guard let requested = screen.modes.first(where: { String($0.number) == value }),
                    live.contains(requested), live.contains(where: { String($0.number) == original })
                else {
                    throw EngineError(message: "This mode is no longer available. Refresh your display list.")
                }
            } else {
                let list = try api.read("xdrPresetList", display: target.id).components(separatedBy: .newlines)
                guard list.contains(original), list.contains(value) else {
                    throw EngineError(message: "This reference preset is unavailable.")
                }
            }
            trial = Trial(
                device: target, key: key, original: original, proposed: value, deadline: Date().addingTimeInterval(15))
            previewTimer = Task {
                do { try await Task.sleep(for: .seconds(15)) } catch { return }
                await revert()
            }
            try api.write(key, value: value, display: target.id)
            try await verify(key, value: value, display: target.id)
        } catch {
            issue = error.localizedDescription
            if trial != nil { await revert() }
        }
    }

    func keep() {
        guard trial != nil, !switching else { return }
        finishPreview()
    }

    func revert() async {
        guard let active = trial else { return }
        switching = true
        defer { switching = false }
        do {
            guard let target = try devices().first(where: { $0.uid == active.device.uid }) else {
                throw EngineError(message: "Reconnect \(active.device.name) to restore its previous setting.")
            }
            try api.write(active.key, value: active.original, display: target.id)
            try await verify(active.key, value: active.original, display: target.id)
            finishPreview()
        } catch {
            issue = "Couldn’t restore the previous setting. " + error.localizedDescription
        }
    }

    private func verify(_ key: String, value: String, display: String) async throws {
        // macOS can acknowledge a change before a monitor finishes switching.
        let cutoff = ContinuousClock.now.advanced(by: .seconds(2))
        repeat {
            if try api.read(key, display: display) == value { return }
            try await Task.sleep(for: .milliseconds(140))
        } while ContinuousClock.now < cutoff
        throw EngineError(message: "macOS didn’t report the requested setting.")
    }

    private func finishPreview() {
        api.finishTrial()
        previewTimer?.cancel()
        previewTimer = nil
        trial = nil
        refresh(after: .milliseconds(600))
    }
}
