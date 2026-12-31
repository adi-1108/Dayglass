import SwiftUI

extension Delegate {
    /// Read-only diagnostics. Never load the user's automations or capture
    /// the desktop. Rasterize just the app's own views in an offscreen window.
    func captureUI(_ path: String) async {
        do {
            let folder = URL(fileURLWithPath: path, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            model.page = .modes
            try model.loadScreens()
            for screen in model.screens {
                print(
                    "\(screen.name) · \(screen.mode?.title ?? "no mode") · \(screen.modes.count) modes · \(screen.presets.count) presets · \(screen.levels.map(\.key).sorted())"
                )
                print("Video rates", screen.rates.map { "\($0.fps) → \($0.rate)" })
            }
            let art = VStack(spacing: 0) {
                HStack(spacing: 0) {
                    Landscape(phase: 0)
                    Landscape(phase: 1)
                }
                HStack(spacing: 0) {
                    Landscape(phase: 2)
                    Landscape(phase: 3)
                }
            }
            try await image(art, size: NSSize(width: 800, height: 500), url: folder.appending(path: "Artwork.png"))
            for page in Page.allCases {
                model.page = page
                try await image(
                    Dashboard(model: model), size: NSSize(width: 1080, height: 736),
                    url: folder.appending(path: page.rawValue + ".png"))
            }
            for page in Page.allCases {
                model.page = page
                try await image(
                    Dashboard(model: model), size: NSSize(width: 912, height: 570),
                    url: folder.appending(path: page.rawValue + "-small.png"))
            }
            if let screen = model.selected {
                let menu = QuickMenu(model: model) {}
                let controls = menu.controls(screen)
                let host = NSWindow(
                    contentRect: controls.bounds, styleMask: [.borderless], backing: .buffered, defer: false)
                host.appearance = NSAppearance(named: .darkAqua)
                host.isReleasedWhenClosed = false
                host.contentView = controls
                controls.layoutSubtreeIfNeeded()
                controls.displayIfNeeded()
                try bitmap(controls, url: folder.appending(path: "MenuControl.png"))
                host.close()
            }
            NSApp.stop(nil)
            NSApp.postEvent(
                NSEvent.otherEvent(
                    with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                    context: nil, subtype: 0, data1: 0, data2: 0)!, atStart: true)
        } catch {
            FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
            exit(1)
        }
    }

    private func image<V: View>(_ view: V, size: NSSize, url: URL) async throws {
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
        window.contentView = host
        await Task.yield()
        host.layoutSubtreeIfNeeded()
        host.displayIfNeeded()
        try bitmap(host, url: url)
        window.close()
    }

    private func bitmap(_ host: NSView, url: URL) throws {
        let bounds = host.bounds
        guard let rep = host.bitmapImageRepForCachingDisplay(in: bounds) else {
            throw EngineError(message: "No bitmap context")
        }
        host.cacheDisplay(in: bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else {
            throw EngineError(message: "No PNG output")
        }
        try png.write(to: url, options: .atomic)
    }

    /// Sample physical footprint after the renderer settles. No user schedules
    /// or setting commands run in either of the diagnostic processes.
    private func settledBytes() async -> UInt64 {
        var last: UInt64 = 0
        var stable = 0
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        repeat {
            CATransaction.flush()
            var info = task_vm_info_data_t()
            var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.stride)
            let length = Int(count)
            let result = withUnsafeMutablePointer(to: &info) { pointer in
                pointer.withMemoryRebound(to: integer_t.self, capacity: length) {
                    task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
                }
            }
            guard result == KERN_SUCCESS else { exit(2) }
            let current = info.phys_footprint
            stable = abs(Int64(last) - Int64(current)) <= 128 * 1024 ? stable + 1 : 0
            last = current
            if stable >= 5 { break }
            try? await Task.sleep(for: .milliseconds(160))
        } while ContinuousClock.now < deadline
        return last
    }

    private func mib(_ bytes: UInt64) -> String {
        String(format: "%.2f MiB", Double(bytes) / 1_048_576)
    }

    func checkMemory() async {
        print("Menu bar at launch", mib(await settledBytes()))
        autoreleasepool {
            model.refreshForMenu()
            let quick = QuickMenu(model: model) {}
            precondition(quick.content().items.count > 4)
        }
        print("After quick controls", mib(await settledBytes()))
        openWindow()
    }

    func measurePanel() async {
        guard model.connected, let client else { exit(3) }
        let bytes = await settledBytes()
        do { _ = try client.ask(PanelRequest(.measurement, value: String(bytes))) } catch { exit(4) }
        let deadline = ContinuousClock.now.advanced(by: .seconds(3))
        while !receivedUpdate && ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(30))
        }
        guard receivedUpdate else { exit(5) }
        window.close()
    }

    func reportClosed(panel: UInt64) async {
        let menu = await settledBytes()
        print("Dashboard process", mib(panel))
        print("After closing dashboard", mib(menu))
        print("PASS · Owner notification received and dashboard released")
        quitAfterPanel()
    }
}
