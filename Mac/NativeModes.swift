import CoreGraphics
import Foundation
import IOKit.graphics

/// Quartz mode objects live only for the duration of a query or switch.
/// Use the display's actual I/O Kit IDs, including zero, never list positions.
@MainActor final class NativeModes {
    private enum Failure: LocalizedError {
        case unavailable, mirrored
        case rejected(CGError)
        var errorDescription: String? {
            switch self {
            case .unavailable: return "This display mode is unavailable. Refresh and try again."
            case .mirrored: return "Turn off display mirroring before previewing an individual display mode."
            case .rejected(let error): return "macOS refused the display mode (\(error.rawValue))."
            }
        }
    }

    func read(_ key: String, id: CGDirectDisplayID) throws -> String {
        guard id != 0, CGDisplayIsOnline(id) != 0, let current = CGDisplayCopyDisplayMode(id) else {
            throw Failure.unavailable
        }
        switch key {
        case "displayModeNumber": return String(number(current))
        case "resolution": return size(current)
        case "refreshRate": return rate(current, id: id)
        case "hiDPI": return current.pixelWidth > current.width ? "on" : "off"
        case "displayModeList":
            let modes = try available(id)
            var result = ""
            result.reserveCapacity(modes.count * 40)
            for mode in modes {
                if !result.isEmpty { result.append("\n") }
                result += "\(number(mode)) - \(size(mode))"
                if mode.pixelWidth > mode.width { result += " HiDPI" }
                result += " " + rate(mode, id: id)
                if let bits = depth(mode) { result += " \(bits)bpc" }
                if mode.ioFlags & UInt32(kDisplayModeDefaultFlag) != 0 { result += " Default" }
            }
            return result
        default: throw Failure.unavailable
        }
    }

    func set(_ requested: UInt32, id: CGDirectDisplayID) throws {
        guard id != 0, CGDisplayIsOnline(id) != 0 else { throw Failure.unavailable }
        guard CGDisplayIsInMirrorSet(id) == 0 else { throw Failure.mirrored }
        guard let mode = try available(id).first(where: { number($0) == requested }) else {
            throw Failure.unavailable
        }
        // This process-scoped change also rolls back on abnormal termination.
        let result = CGDisplaySetDisplayMode(id, mode, nil)
        guard result == .success else { throw Failure.rejected(result) }
    }

    private func available(_ id: CGDirectDisplayID) throws -> [CGDisplayMode] {
        let options = [kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanTrue] as CFDictionary
        guard let all = CGDisplayCopyAllDisplayModes(id, options) as? [CGDisplayMode] else {
            throw Failure.unavailable
        }
        var seen = Set<UInt32>()
        let modes = all.filter { mode in
            mode.isUsableForDesktopGUI() && mode.width > 0 && mode.height > 0 && seen.insert(number(mode)).inserted
        }
        guard !modes.isEmpty else { throw Failure.unavailable }
        return modes
    }

    private func number(_ mode: CGDisplayMode) -> UInt32 { UInt32(bitPattern: mode.ioDisplayModeID) }
    private func size(_ mode: CGDisplayMode) -> String { "\(mode.width)x\(mode.height)" }

    private func rate(_ mode: CGDisplayMode, id: CGDirectDisplayID) -> String {
        let hz = mode.refreshRate
        guard hz.isFinite, hz > 0, hz <= 2000 else { return "Unknown" }
        // Apple's built-in ProMotion panels advertise the adaptive setting
        // as 120 Hz. Never treat this as a fixed cadence when matching video.
        if CGDisplayIsBuiltin(id) != 0 && abs(hz - 120) < 0.001 { return "ProMotion" }
        let hundredths = Int((hz * 100).rounded())
        let whole = hundredths / 100
        let fraction = hundredths % 100
        if fraction == 0 { return "\(whole)Hz" }
        return "\(whole).\(fraction < 10 ? "0" : "")\(fraction)Hz"
    }

    // The deprecated pixelEncoding getter reports 8 bpc even on XDR.
    // Read optional mode metadata for the label only. Missing metadata
    // leaves the depth blank and never changes the target mode number.
    private func depth(_ mode: CGDisplayMode) -> Int? {
        let metadata = String(describing: mode)
        guard let start = metadata.range(of: "BitsPerSample = ")?.upperBound,
            let bits = Int(metadata[start...].prefix(while: { $0.isNumber })),
            (1...32).contains(bits)
        else { return nil }
        return bits
    }
}
