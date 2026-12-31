import AppKit

@MainActor protocol Transport: AnyObject {
    func devices() throws -> [Device]
    func read(_ key: String, display: String) throws -> String
    func write(_ key: String, value: String, display: String) throws
    func beginPreview(_ display: String)
    func finishPreview(_ display: String)
    func finishTrial()
    func libraryChanged()
}

extension Transport {
    func beginPreview(_ display: String) {}
    func finishPreview(_ display: String) {}
    func finishTrial() {}
    func libraryChanged() {}
}

/// All display access stays in this process. Hold only the last identity
/// per screen so a recycled display ID cannot receive a queued adjustment.
@MainActor final class NativeDisplay: Transport {
    private let light = NativeLight()
    private let modes = NativeModes()
    private let reference = NativeReference()
    private let colors = NativeColor()
    private var identities: [UInt32: String] = [:]
    private var software = Set<UInt32>()
    private let invalid = EngineError(message: "Display or control unavailable. Refresh and try again.")

    private func uid(_ id: UInt32) -> String? {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String
    }

    func devices() throws -> [Device] {
        var current: [UInt32: String] = [:]
        var result = [Device]()
        for screen in NSScreen.screens {
            guard let n = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
                continue
            }
            let id = n.uint32Value
            guard id != 0, CGDisplayIsActive(id) != 0, let uuid = uid(id), current[id] == nil else { continue }
            current[id] = uuid
            result.append(Device(id: String(id), uid: uuid, name: screen.localizedName))
        }
        for (id, uuid) in identities {
            if current[id] != uuid {
                colors.forget(id)
                software.remove(id)
            } else {
                colors.reconcile(id)
            }
        }
        identities = current
        return result
    }

    func read(_ key: String, display: String) throws -> String {
        guard let id = UInt32(display), identities[id] != nil else { throw invalid }
        switch key {
        case "brightness":
            if let value = try? light.read(key, id: id) {
                software.remove(id)
                return value
            }
            guard CGDisplayGammaTableCapacity(id) >= 2 else { throw invalid }
            software.insert(id)
            return try colors.read(key, id: id)
        case "brightnessMethod": return software.contains(id) ? "Software" : "Hardware"
        case "autoBrightness", "brightnessNits": return try light.read(key, id: id)
        case "softwareBrightness", "contrast", "inverted", "suspendImageAdjustments":
            guard CGDisplayGammaTableCapacity(id) >= 2 else { throw invalid }
            return try colors.read(key, id: id)
        case "displayModeList", "displayModeNumber", "resolution", "refreshRate", "hiDPI":
            return try modes.read(key, id: id)
        case "xdrPreset", "xdrPresetList": return try reference.read(key, id: id)
        default: throw invalid
        }
    }

    func write(_ key: String, value: String, display: String) throws {
        guard let id = UInt32(display), id > 0, String(id) == display, CGDisplayIsActive(id) != 0,
            let expected = identities[id], uid(id) == expected
        else { throw invalid }
        switch key {
        case "brightness" where software.contains(id): try colors.write(key, value: value, id: id)
        case "brightness", "autoBrightness": try light.write(key, value: value, id: id)
        case "contrast", "softwareBrightness", "inverted", "suspendImageAdjustments":
            try colors.write(key, value: value, id: id)
        case "displayModeNumber":
            guard let number = UInt32(value), String(number) == value else { throw invalid }
            try modes.set(number, id: id)
        case "xdrPreset": try reference.set(value, id: id)
        default: throw invalid
        }
    }

    private var previewIdentity: String?
    func beginPreview(_ display: String) {
        guard let id = UInt32(display), let expected = identities[id], uid(id) == expected else { return }
        previewIdentity = expected
        colors.beginPreview(id)
    }
    func finishPreview(_ display: String) {
        defer { previewIdentity = nil }
        guard let id = UInt32(display), let expected = previewIdentity, uid(id) == expected else {
            colors.finishPreview(0)
            return
        }
        colors.finishPreview(id)
    }

    func restore() {
        for (id, expected) in identities where uid(id) != expected || CGDisplayIsActive(id) == 0 { colors.forget(id) }
        colors.restoreAll()
    }
}
