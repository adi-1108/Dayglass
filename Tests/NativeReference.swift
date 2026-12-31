import CoreGraphics
import Foundation

/// Read-only. No test path can send a display change.
@main @MainActor enum CheckReferencePresets {
    static func main() throws {
        let valid = ["PresetValid": true, "PresetName": "Photo"] as NSDictionary
        precondition(NativeReference.name(valid) == "Photo")
        for invalid: NSDictionary in [
            ["PresetValid": 1, "PresetName": "Fake boolean"],
            ["PresetValid": false, "PresetName": "Disabled"],
            ["PresetValid": true, "PresetName": "A\nB"],
            ["PresetValid": true, "PresetName": " "],
            ["PresetValid": true, "PresetName": 5],
        ] {
            precondition(NativeReference.name(invalid) == nil)
        }
        let presets = NativeReference.unique(["Factory", nil, "Duplicate", "Photo", "Duplicate"])
        precondition(presets == [0: "Factory", 3: "Photo"])
        let native = NativeReference()
        precondition((try? native.read("xdrPreset", id: 0)) == nil)
        if CommandLine.arguments.contains("--live") {
            let id = CGMainDisplayID()
            let active = try native.read("xdrPreset", id: id)
            let list = try native.read("xdrPresetList", id: id).components(separatedBy: .newlines)
            precondition(list.contains(active) && Set(list).count == list.count)
            print("Read \(list.count) reference presets. Active preset is \(active).")
        }
        print("PASS · XDR metadata validation, unsupported IDs and sparse preset slots")
    }
}
