import AppKit

#if !SESSION_CHECKS
    @main @MainActor enum Check {
        static func main() async throws {
            _ = blood_thread_enter()
            defer { blood_thread_leave() }
            let transport = Simulated()
            let model = Model(api: transport, file: nil)
            if CommandLine.arguments.contains("--overview") {
                transport.values["displayModeList"]! += """

                    3 - 1280x832 HiDPI ProMotion 10bpc
                    4 - 1680x1080 HiDPI ProMotion 10bpc
                    5 - 1600x1000 ProMotion 10bpc
                    6 - 1550x990 HiDPI ProMotion 8bpc
                    7 - 1512x982 HiDPI 60Hz 10bpc
                    8 - 1512x982 HiDPI 60Hz 10bpc
                    9 - 1512x982 48Hz 10bpc
                    """
                transport.values["softwareBrightness"] = "0.76"
                transport.values["contrast"] = "0.2"
                transport.values["suspendImageAdjustments"] = "on"
                transport.values["inverted"] = "on"
                try model.loadScreens()
                let screen = model.screens[0]
                precondition(model.page == .controls && screen.presets.count == 2)
                precondition(screen.shortcuts.largerText?.number == 3 && screen.shortcuts.moreSpace?.number == 4)
                precondition(screen.shortcuts.refresh.map(\.number) == [1, 7])
                let queries = transport.reads.count
                model.page = .modes
                model.page = .controls
                precondition(queries == transport.reads.count)
                model.linked = true
                model.resetFilters()
                await model.flush()
                precondition(transport.writes.count == 8 && model.canUndo)
                precondition(
                    model.screens.allSatisfy { $0.level("softwareBrightness") == 0 && $0.level("contrast") == 0 })
                precondition(
                    model.screens.allSatisfy { $0.level("brightness") == 57 && $0.level("autoBrightness") == 1 })
                model.undo()
                await model.flush()
                precondition(
                    model.screens.allSatisfy { $0.level("softwareBrightness") == 24 && $0.level("inverted") == 1 })
                precondition(!model.canUndo && transport.writes.count == 16)
                let saved = model.saveScene("  Edit • warm  ")
                precondition(saved && model.quickScenes.last?.name == "Edit • warm")
                let scene = model.library.scenes[0]
                precondition(scene.levels.map(\.key).sorted() == ["brightness", "contrast", "softwareBrightness"])
                let rule = Rule(sceneID: scene.id, uid: screen.uid, minute: 62, days: [1, 2, 3])
                precondition(model.saveRule(rule))
                var conflict = rule
                conflict.id = "new"
                precondition(!model.saveRule(conflict) && model.library.rules == [rule])
                model.togglePin(scene)
                precondition(model.quickScenes.count == 4)
                model.togglePin(scene)
                let restored = try JSONDecoder().decode(Library.self, from: JSONEncoder().encode(model.library))
                precondition(restored.pinned == scene.id)
                let old = try JSONDecoder().decode(
                    Library.self, from: Data(#"{"scenes":[],"rules":[],"favorites":{}}"#.utf8))
                precondition(old.pinned == nil)
                model.removeRule(rule)
                model.removeScene(scene)
                precondition(model.library.pinned == nil && model.quickScenes.count == 4)
                model.setWindowOpen(false)
                precondition(model.screens.allSatisfy { $0.shortcuts.refresh.isEmpty })
                print(
                    "PASS · Safe scale steps, refresh choices, linked reset and undo, scene compatibility, pins and conflicting schedules"
                )
                return
            }
            if CommandLine.arguments.contains("--companion") {
                model.runsSchedule = false
                try model.loadScreens()
                let screen = model.screens[0]
                let now = Date()
                let parts = Calendar.current.dateComponents([.hour, .minute, .weekday], from: now)
                let rule = Rule(
                    sceneID: "night", uid: screen.uid, minute: parts.hour! * 60 + parts.minute!,
                    days: [parts.weekday! - 1])
                precondition(model.saveRule(rule))
                model.tick(now)
                await model.flush()
                precondition(model.upcoming.first?.id == rule.id && model.upcoming.first?.after == 0)
                precondition(transport.writes.isEmpty, "The companion must never run the scheduled hardware change")
                model.adjust("contrast", 14)
                await model.flush()
                precondition(model.canUndo)
                transport.values["contrast"] = "-0.2"
                try model.loadScreens(pictureOnly: true)
                precondition(!model.canUndo, "An external adjustment must invalidate stale undo")
                precondition(model.selected?.mode?.number == 1 && model.selected?.shortcuts.refresh.count == 1)
                print("PASS · Dashboard agenda, no duplicate schedule writes, external change invalidates stale undo")
                return
            }
            if CommandLine.arguments.contains("--compact") {
                model.setWindowOpen(false)
                try model.loadScreens()
                precondition(model.screens.count == 2 && model.screens[0].modes.isEmpty)
                precondition(
                    !transport.reads.contains("displayModeList") && !transport.reads.contains("brightnessNits"))
                precondition(!transport.reads.contains("xdrPresetList") && model.selected?.level("brightness") == 57)
                model.setWindowOpen(true)
                model.page = .modes
                try model.loadScreens()
                precondition(model.selected?.modes.count == 2 && model.selected?.presets.count == 2)
                model.setWindowOpen(false)
                precondition(model.screens.allSatisfy { $0.modes.isEmpty && $0.presets.isEmpty && $0.rates.isEmpty })
                print("PASS · On-demand mode discovery and release, compact startup with no nits or preset queries")
                return
            }
            model.page = .modes
            try model.loadScreens()
            if CommandLine.arguments.contains("--safety") {
                transport.ignoreMode = true
                await model.preview("displayModeNumber", "2")
                precondition(model.trial == nil && model.issue != nil && transport.values["displayModeNumber"] == "1")
                transport.ignoreMode = false
                try model.loadScreens()
                await model.preview("displayModeNumber", "2")
                precondition(model.trial != nil)
                transport.ignoreMode = true
                await model.revert()
                precondition(model.trial != nil && model.issue != nil)
                transport.ignoreMode = false
                await model.revert()
                precondition(model.trial == nil && transport.values["displayModeNumber"] == "1")
                try model.loadScreens()
                precondition(model.screens.first?.rates.map(\.fps) == [])
                model.adjust("brightness", 75)
                model.displaysChanged()
                await model.flush()
                precondition(!transport.writes.contains { $0.1 == "brightness" })
                print("PASS · Unapplied mode, failed restoration, retry and display disconnect")
                return
            }
            precondition(model.screens.count == 2 && model.scenes.count == 4)
            precondition(transport.writes.isEmpty && model.selected?.mode?.number == 1)
            model.linked = true
            for n in 20...64 { model.adjust("brightness", n) }
            await model.flush()
            precondition(transport.writes.count == 2 && transport.writes.allSatisfy { $0.2 == "0.64" })
            model.undo()
            await model.flush()
            precondition(transport.writes.count == 4 && transport.writes.last?.2 == "0.57")
            model.linked = false
            model.saveScene("Proof")
            precondition(model.scenes.last?.name == "Proof")
            let now = Date()
            let clock = Calendar.current.dateComponents([.hour, .minute, .weekday], from: now)
            let rule = Rule(
                sceneID: "night", uid: model.screens[1].uid, minute: clock.hour! * 60 + clock.minute!,
                days: [clock.weekday! - 1])
            model.saveRule(rule)
            model.tick(now)
            model.tick(now)
            await model.flush()
            precondition(transport.writes.count == 6 && transport.writes.suffix(2).allSatisfy { $0.0 == "2" })
            let restored = try JSONDecoder().decode(Library.self, from: JSONEncoder().encode(model.library))
            precondition(restored.rules == [rule] && restored.scenes.first?.name == "Proof")
            await model.preview("displayModeNumber", "2")
            precondition(model.trial != nil && transport.values["displayModeNumber"] == "2")
            await model.revert()
            precondition(model.trial == nil && transport.values["displayModeNumber"] == "1")
            await model.preview("xdrPreset", "Invalid")
            precondition(model.trial == nil && transport.values["xdrPreset"] == "Studio")
            await model.preview("xdrPreset", "Photo")
            model.keep()
            precondition(model.trial == nil && transport.values["xdrPreset"] == "Photo")
            transport.fail = true
            model.adjust("brightness", 88)
            await model.flush()
            precondition(model.issue != nil && model.selected?.level("brightness") != 88)
            print("PASS · Discovery, coalescing, undo, persistence codec, schedule, preview, restoration and rejection")
        }
    }

#endif

@MainActor final class Simulated: Transport {
    let records = """
        {"deviceType":"Display","displayID":"1","UUID":"00000000-0000-0000-0000-000000000001","name":"Built-in Display"},
        {"deviceType":"Display","displayID":"2","UUID":"00000000-0000-0000-0000-000000000002","name":"Studio Display"}
        """
    var values = [
        "brightness": "0.57", "contrast": "0.0", "softwareBrightness": "1.0", "inverted": "off",
        "autoBrightness": "on", "displayModeNumber": "1", "xdrPreset": "Studio", "xdrPresetList": "Studio\nPhoto",
        "displayModeList": "1 - 1512x982 HiDPI ProMotion 10bpc Current Default\n2 - 1728x1117 HiDPI 60Hz 10bpc",
    ]
    var writes: [(String, String, String)] = []
    var began = [String]()
    var finished = [String]()
    func beginPreview(_ display: String) { began.append(display) }
    func finishPreview(_ display: String) { finished.append(display) }
    var fail = false
    var ignoreMode = false
    var reads: [String] = []
    func devices() throws -> [Device] { try Engine.call(5, Data(records.utf8)) }
    func read(_ key: String, display: String) throws -> String {
        reads.append(key)
        guard let value = values[key] else { throw EngineError(message: "Unavailable") }
        return value
    }
    func write(_ key: String, value: String, display: String) throws {
        if fail { throw EngineError(message: "Rejected") }
        writes.append((display, key, value))
        if !ignoreMode || key != "displayModeNumber" { values[key] = value }
    }
}
