import CoreGraphics
import Foundation

/// Standalone, read-only check. Even its negative paths do not call set().
@main @MainActor enum NativeModeChecks {
    static func main() throws {
        let api = NativeModes()
        let id = CGMainDisplayID()
        guard let active = CGDisplayCopyDisplayMode(id) else { fatalError("No main display") }
        let current = try api.read("displayModeNumber", id: id)
        let resolution = try api.read("resolution", id: id)
        let rate = try api.read("refreshRate", id: id)
        let scale = try api.read("hiDPI", id: id)
        let list = try api.read("displayModeList", id: id)
        let lines = list.split(separator: "\n").map { $0.split(separator: " ") }
        precondition(!lines.isEmpty && lines.allSatisfy { $0.count >= 4 && $0[1] == "-" })
        precondition(Set(lines.map { $0[0] }).count == lines.count)
        precondition(current == String(UInt32(bitPattern: active.ioDisplayModeID)))
        precondition(resolution == "\(active.width)x\(active.height)")
        precondition(scale == (active.pixelWidth > active.width ? "on" : "off"))
        guard let line = lines.first(where: { $0[0] == current }) else { fatalError("Missing current mode") }
        precondition(line[2] == resolution && line.contains(Substring(rate)))
        precondition(line.contains("HiDPI") == (scale == "on"))
        precondition((try? api.read("displayModeList", id: 0)) == nil)
        precondition((try? api.read("unknown", id: id)) == nil)
        print("Verified", lines.count, "modes. Active", line.joined(separator: " "))
        print("Rates", Set(lines.compactMap { $0.first { $0.hasSuffix("Hz") || $0 == "ProMotion" } }))
    }
}
