import Foundation

@main @MainActor enum ColorTests {
    static func main() throws {
        _ = blood_thread_enter()
        defer { blood_thread_leave() }
        let base = Ramp(red: [0, 0.4, 1], green: [0, 0.5, 1], blue: [0, 0.45, 0.98])
        var table = base
        var writes = 0
        let colors = NativeColor(
            snapshot: { _ in table },
            install: { _, ramp in
                table = ramp
                writes += 1
            })
        let id: UInt32 = 1
        try colors.write("softwareBrightness", value: "0.5", id: id)
        precondition(table.red[1] == 0.2 && table.blue[2] == 0.49)
        try colors.write("softwareBrightness", value: "0.8", id: id)
        precondition(abs(table.red[1] - 0.32) < 0.0001)
        try colors.write("inverted", value: "on", id: id)
        precondition(table.green.first == 0.8 && table.green.last == 0)
        try colors.write("suspendImageAdjustments", value: "on", id: id)
        precondition(table == base)
        try colors.write("suspendImageAdjustments", value: "off", id: id)
        precondition(table.red[2] == 0)
        colors.restoreAll()
        precondition(table == base)
        try colors.write("brightness", value: "0.25", id: id)
        let dimmed = table
        colors.beginPreview(id)
        table.red[0] = 0.12
        colors.reconcile(id)
        table = base
        colors.finishPreview(id)
        precondition(table == dimmed, "Reverting to the original calibration must restore dimming")
        colors.beginPreview(id)
        table.red[0] = 0.11
        let external = table
        colors.finishPreview(id)
        precondition(table == external, "Never apply a stale ramp to a new calibration")
        colors.restoreAll()
        precondition(table == external)
        table = base
        try colors.write("brightness", value: "0.25", id: id)
        let before = writes
        table.red[0] = 0.1
        colors.restoreAll()
        precondition(writes == before && table.red[0] == 0.1)
        do {
            try colors.write("contrast", value: "nan", id: id)
            fatalError("Accepted an invalid control")
        } catch {}
        precondition(writes == before)
        print("PASS · calibrated RGB, no stacking, bypass, preview rollback, quit restoration and external ownership")
    }
}
