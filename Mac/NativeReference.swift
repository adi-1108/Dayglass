import ColorSync
import CoreGraphics
import Foundation

/// CoreDisplay's reference-mode API is private. Load it once on demand and
/// keep neither preset dictionaries nor indices across display changes.
@MainActor final class NativeReference {
    private enum Failure: LocalizedError {
        case unavailable, changed, rejected
        var errorDescription: String? {
            switch self {
            case .unavailable: "Reference presets are unavailable for this display."
            case .changed: "This display or its presets changed. Refresh and try again."
            case .rejected: "macOS declined the reference preset."
            }
        }
    }

    private struct API {
        typealias Count = @convention(c) (UInt32) -> UInt32
        typealias Active = @convention(c) (UInt32) -> Int32
        typealias CopyPreset = @convention(c) (UInt32, UInt32) -> Unmanaged<CFDictionary>?
        typealias Activate = @convention(c) (UInt32, UInt32) -> Bool

        let count: Count
        let active: Active
        let copy: CopyPreset
        let activate: Activate

        init?() {
            guard
                let handle = dlopen(
                    "/System/Library/Frameworks/CoreDisplay.framework/CoreDisplay", RTLD_LOCAL | RTLD_LAZY)
            else { return nil }
            guard let count = dlsym(handle, "CoreDisplay_Display_GetPresetCount"),
                let active = dlsym(handle, "CoreDisplay_Display_GetActivePresetIndex"),
                let copy = dlsym(handle, "CoreDisplay_Display_CopyPreset"),
                let activate = dlsym(handle, "CoreDisplay_Display_SetActivePresetIndex")
            else {
                dlclose(handle)
                return nil
            }
            self.count = unsafeBitCast(count, to: Count.self)
            self.active = unsafeBitCast(active, to: Active.self)
            self.copy = unsafeBitCast(copy, to: CopyPreset.self)
            self.activate = unsafeBitCast(activate, to: Activate.self)
        }
    }
    private static let api = API()

    static func name(_ fields: NSDictionary) -> String? {
        guard let valid = fields["PresetValid"] as? NSNumber, CFGetTypeID(valid) == CFBooleanGetTypeID(),
            valid.boolValue, let label = fields["PresetName"] as? String, label.utf8.count <= 1024,
            !label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            label.rangeOfCharacter(from: .controlCharacters.union(.newlines)) == nil
        else { return nil }
        return label
    }

    /// The UI identifies a mode by name. Exclude ambiguous duplicates,
    /// retaining the original sparse slot numbers for the native setter.
    static func unique(_ names: [String?]) -> [UInt32: String] {
        var seen = Set<String>()
        var duplicates = Set<String>()
        var slots: [UInt32: String] = [:]
        for (index, name) in names.enumerated() {
            guard let name else { continue }
            if seen.insert(name).inserted { slots[UInt32(index)] = name } else { duplicates.insert(name) }
        }
        return slots.filter { !duplicates.contains($0.value) }
    }

    private func state(_ id: CGDirectDisplayID) throws -> (API, UInt32, UInt32) {
        guard id != 0, CGDisplayIsOnline(id) != 0, CGDisplayIsActive(id) != 0,
            CGDisplayIsInMirrorSet(id) == 0, let api = Self.api
        else { throw Failure.unavailable }
        let count = api.count(id)
        guard (1...512).contains(count), let current = UInt32(exactly: api.active(id)), current < count
        else { throw Failure.unavailable }
        return (api, count, current)
    }

    private func label(_ api: API, _ id: CGDirectDisplayID, _ slot: UInt32) -> String? {
        guard let fields = api.copy(id, slot)?.takeRetainedValue() else { return nil }
        return Self.name(fields as NSDictionary)
    }

    func read(_ key: String, id: CGDirectDisplayID) throws -> String {
        let (api, count, current) = try state(id)
        switch key {
        case "xdrPreset":
            guard let name = label(api, id, current) else { throw Failure.unavailable }
            return name
        case "xdrPresetList":
            let slots = Self.unique((0..<count).map { label(api, id, $0) })
            guard slots[current] != nil else { throw Failure.unavailable }
            return slots.keys.sorted().compactMap { slots[$0] }.joined(separator: "\n")
        default: throw Failure.unavailable
        }
    }

    func set(_ preset: String, id: CGDirectDisplayID) throws {
        let (api, count, active) = try state(id)
        guard let original = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { throw Failure.changed }
        let slots = Self.unique((0..<count).map { label(api, id, $0) })
        guard slots[active] != nil, let target = slots.first(where: { $0.value == preset })?.key
        else { throw Failure.changed }
        if target == active { return }
        let (_, freshCount, freshActive) = try state(id)
        guard freshCount == count, freshActive == active, label(api, id, target) == preset,
            let live = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue(), CFEqual(original, live)
        else { throw Failure.changed }
        // Model.preview verifies the result and owns the timed rollback.
        guard api.activate(id, target) else { throw Failure.rejected }
    }
}
