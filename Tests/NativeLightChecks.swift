import CoreGraphics
import Foundation

/// Run on the built-in screen of a Mac with ambient light sensing.
/// Read-only check. No set calls, even for invalid inputs.
@main @MainActor enum NativeLightChecks {
    static func main() throws {
        let light = NativeLight()
        let id = CGMainDisplayID()
        guard CGDisplayIsBuiltin(id) != 0 else {
            print("SKIP · Make the built-in screen the main display for this test.")
            return
        }
        let brightness = try light.read("brightness", id: id)
        let automatic = try light.read("autoBrightness", id: id)
        precondition(Float(brightness).map { (0...1).contains($0) } == true)
        precondition(["on", "off"].contains(automatic))
        precondition((try? light.read("brightness", id: 0)) == nil)
        precondition((try? light.read("unsupported", id: id)) == nil)
        print("PASS · Native brightness \(brightness), automatic \(automatic)")
        if let nits = try? light.read("brightnessNits", id: id) {
            precondition(Float(nits).map { $0.isFinite && $0 > 0 } == true)
            print("PASS · macOS reports \(nits) nits")
        }
    }
}
