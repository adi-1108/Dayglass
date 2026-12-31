import CoreGraphics
import Foundation

/// Three small tables allocated only while this display has an active filter.
struct Ramp: Equatable {
    var red, green, blue: [Float]

    static func read(_ id: UInt32) throws -> Self {
        let capacity = CGDisplayGammaTableCapacity(id)
        guard (2...65536).contains(capacity) else { throw unavailable }
        var r = [Float](repeating: 0, count: Int(capacity))
        var g = r
        var b = r
        var count: UInt32 = 0
        guard CGGetDisplayTransferByTable(id, capacity, &r, &g, &b, &count) == .success,
            count > 1, count <= capacity
        else { throw unavailable }
        if count < capacity {
            r.removeLast(Int(capacity - count))
            g.removeLast(Int(capacity - count))
            b.removeLast(Int(capacity - count))
        }
        return Ramp(red: r, green: g, blue: b)
    }

    static func install(_ id: UInt32, _ ramp: Self) throws {
        guard CGSetDisplayTransferByTable(id, UInt32(ramp.red.count), ramp.red, ramp.green, ramp.blue) == .success
        else { throw unavailable }
    }

    func adjusted(_ gain: Float, _ contrast: Float, _ invert: Bool) throws -> Self {
        func channel(_ input: [Float]) throws -> [Float] {
            let count = input.count
            var out = [Float](repeating: 0, count: count)
            guard dg_tone(input, count, &out, count, gain, contrast, invert), blood_last_trap_code() == 0
            else { throw Self.unavailable }
            return out
        }
        return try Ramp(red: channel(red), green: channel(green), blue: channel(blue))
    }

    static let unavailable = EngineError(message: "This display does not accept color adjustments in its current mode.")
}

@MainActor final class NativeColor {
    private struct Settings: Equatable {
        var brightness: Float = 1
        var dim: Float = 1
        var contrast: Float = 0
        var inverted = false
        var bypass = false
    }
    private struct Applied {
        let original: Ramp
        let observed: Ramp
    }

    private let snapshot: (UInt32) throws -> Ramp
    private let install: (UInt32, Ramp) throws -> Void
    private var settings = [UInt32: Settings]()
    private var applied = [UInt32: Applied]()
    private var checkpoint: (id: UInt32, state: Settings, ramp: Applied)?

    init(
        snapshot: @escaping (UInt32) throws -> Ramp = Ramp.read,
        install: @escaping (UInt32, Ramp) throws -> Void = Ramp.install
    ) {
        self.snapshot = snapshot
        self.install = install
    }

    func read(_ key: String, id: UInt32) throws -> String {
        let state = settings[id] ?? Settings()
        switch key {
        case "brightness": return String(state.brightness)
        case "softwareBrightness": return String(state.dim)
        case "contrast": return String(state.contrast)
        case "inverted": return state.inverted ? "on" : "off"
        case "suspendImageAdjustments": return state.bypass ? "on" : "off"
        default: throw Ramp.unavailable
        }
    }

    func write(_ key: String, value: String, id: UInt32) throws {
        func numeric(_ range: ClosedRange<Float>) throws -> Float {
            guard let v = Float(value), v.isFinite, range.contains(v) else { throw Ramp.unavailable }
            return v
        }
        func toggle() throws -> Bool {
            guard value == "on" || value == "off" else { throw Ramp.unavailable }
            return value == "on"
        }
        var next = settings[id] ?? Settings()
        switch key {
        case "brightness": next.brightness = try numeric(0.05...1)
        case "softwareBrightness": next.dim = try numeric(0.2...1)
        case "contrast": next.contrast = try numeric(-0.9...0.9)
        case "inverted": next.inverted = try toggle()
        case "suspendImageAdjustments": next.bypass = try toggle()
        default: throw Ramp.unavailable
        }
        let live = try snapshot(id)
        if let owned = applied[id], owned.observed != live {
            forget(id)
            throw EngineError(message: "Another color adjustment took over. Refresh before trying again.")
        }
        let base = applied[id]?.original ?? live
        if next.bypass || next == Settings() {
            if applied[id] != nil { try install(id, base) }
            applied[id] = nil
        } else {
            let target = try base.adjusted(max(0.05, next.brightness * next.dim), next.contrast, next.inverted)
            try install(id, target)
            do {
                let actual = try snapshot(id)
                guard actual != base || target == base else { throw Ramp.unavailable }
                applied[id] = Applied(original: base, observed: actual)
            } catch {
                try? install(id, live)
                throw error
            }
        }
        settings[id] = next == Settings() ? nil : next
    }

    /// A preset can replace our ramp, then restore the same calibration on
    /// rollback. Keep one checkpoint only for the duration of the preview.
    func beginPreview(_ id: UInt32) {
        checkpoint = nil
        guard let state = settings[id], let ramp = applied[id],
            (try? snapshot(id)) == ramp.observed
        else { return }
        checkpoint = (id, state, ramp)
    }

    func finishPreview(_ id: UInt32) {
        defer { checkpoint = nil }
        guard let saved = checkpoint, saved.id == id, let live = try? snapshot(id) else { return }
        if live == saved.ramp.observed {
            applied[id] = saved.ramp
            settings[id] = saved.state
        } else {
            forget(id)
            // Never write over a new profile, calibration, or another app.
            guard live == saved.ramp.original else { return }
            settings[id] = saved.state
            do { try write("suspendImageAdjustments", value: "off", id: id) } catch { forget(id) }
        }
    }

    func forget(_ id: UInt32) {
        applied[id] = nil
        settings[id] = nil
    }

    func reconcile(_ id: UInt32) {
        if let owned = applied[id], let live = try? snapshot(id), live != owned.observed { forget(id) }
    }

    /// Do not reset ColorSync on every screen. Only put back a table that is
    /// still ours, never overwrite a subsequent calibration or another app.
    func restore(_ id: UInt32) {
        if let owned = applied[id], (try? snapshot(id)) == owned.observed { try? install(id, owned.original) }
        forget(id)
    }

    func restoreAll() {
        for id in Array(settings.keys) { restore(id) }
    }
}
