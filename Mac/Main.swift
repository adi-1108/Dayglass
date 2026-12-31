import AppKit
import SwiftUI

@main @MainActor enum Dayglass {
    static func main() {
        signal(SIGPIPE, SIG_IGN)
        _ = blood_thread_enter()
        guard blood_last_trap_code() == 0 else { exit(1) }
        defer { blood_thread_leave() }
        let app = NSApplication.shared
        app.appearance = NSAppearance(named: .darkAqua)
        let args = Array(CommandLine.arguments.dropFirst())
        let delegate = Delegate(
            capture: args.count == 2 && args.first == "--capture" ? args[1] : nil,
            measure: args == ["--memory-check"] || args == ["--measure-panel"],
            panelClient: args == ["--panel"] || args == ["--measure-panel"] ? PanelClient() : nil)
        app.delegate = delegate
        app.run()
        withExtendedLifetime(delegate) {}
    }
}

@MainActor final class Delegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let capture: String?
    let model: Model
    var window: NSWindow!
    var status: NSStatusItem?
    let displays = NativeDisplay()
    let measure: Bool

    var panel: Process?
    var session: PanelSession?
    var inbox = Data()
    let client: PanelClient?
    var closingWindow = false
    private var changes: DispatchSourceSignal?
    var receivedUpdate = false

    init(capture: String?, measure: Bool, panelClient: PanelClient?) {
        self.client = panelClient
        self.capture = capture
        self.measure = measure
        model = Model(api: panelClient ?? displays, file: capture == nil && !measure ? Library.file : nil)
        super.init()
        model.runsSchedule = panelClient == nil
        model.previewActive = { [weak self] in self?.session?.previewing == true }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let capture {
            Task { await captureUI(capture) }
            return
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(topologyChanged), name: NSWorkspace.didWakeNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(topologyChanged), name: NSApplication.didChangeScreenParametersNotification,
            object: nil)
        if client != nil {
            // Only the owner signals this process after discovery. Keep these
            // notifications separate from synchronous pipe replies.
            signal(SIGUSR1, SIG_IGN)
            let updates = DispatchSource.makeSignalSource(signal: SIGUSR1, queue: .main)
            updates.setEventHandler { [weak self] in
                guard let self else { return }
                self.receivedUpdate = true
                self.model.refresh(pictureOnly: true)
            }
            changes = updates
            updates.resume()
            presentPanel()
            if measure { Task { await measurePanel() } }
            return
        }
        model.setWindowOpen(false)
        model.didWrite = { [weak self] in self?.notifyPanel() }
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        status?.button?.image = NSImage(systemSymbolName: "sun.horizon", accessibilityDescription: "Dayglass")
        status?.button?.action = #selector(showMenu)
        status?.button?.target = self
        model.start()
        if measure {
            Task { await checkMemory() }
        } else if !CommandLine.arguments.contains("--menu-only") {
            openWindow()
        }
    }

    @objc func topologyChanged() { model.displaysChanged() }

    func applicationDidBecomeActive(_ notification: Notification) {
        if window != nil, !measure, capture == nil, !model.loading, let last = model.lastRead,
            Date().timeIntervalSince(last) > 2
        {
            model.refresh()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag && client == nil { openWindow() }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { client != nil }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if model.busy {
            NSSound.beep()
            return false
        }
        return true
    }

    func windowWillClose(_ notification: Notification) {
        closingWindow = true
    }

    func applicationWillTerminate(_ notification: Notification) { displays.restore() }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if model.switching { return .terminateCancel }
        if let panel {
            NSRunningApplication(processIdentifier: panel.processIdentifier)?.terminate()
            return .terminateCancel
        }
        if !model.writesPending && model.trial == nil {
            if !closingWindow && !measure { _ = try? client?.ask(PanelRequest(.quit)) }
            return .terminateNow
        }
        Task {
            await model.flush()
            if model.trial != nil { await model.revert() }
            if !closingWindow && !measure && model.trial == nil { _ = try? client?.ask(PanelRequest(.quit)) }
            sender.reply(toApplicationShouldTerminate: model.trial == nil)
        }
        return .terminateLater
    }

    @objc func showMenu() {
        guard let button = status?.button else { return }
        if session?.previewing == true {
            openWindow()
            return
        }
        model.refreshForMenu()
        let quick = QuickMenu(model: model) { [weak self] in self?.openWindow() }
        let menu = quick.content()
        _ = withExtendedLifetime(quick) {
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.maxY + 3), in: button)
        }
    }

    func presentPanel() {
        if window == nil {
            if !measure { NSApp.setActivationPolicy(.regular) }
            configureMenu()
            model.setWindowOpen(true)
            model.refreshForMenu(full: true)
            model.armTimer()
            window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 1080, height: 736),
                styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.title = "Dayglass"
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.backgroundColor = NSColor(Color.canvas)
            window.delegate = self
            window.contentView = NSHostingView(rootView: Dashboard(model: model).ignoresSafeArea())
            window.minSize = NSSize(width: 912, height: 570)
            window.center()
            if !measure { window.setFrameAutosaveName("Dayglass.Overview") }
        }
        if measure {
            window.orderBack(nil)
            return
        }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    @objc func overview() {
        if window?.attachedSheet == nil && !model.busy { model.page = .controls }
        window?.makeKeyAndOrderFront(nil)
    }
    @objc func navigate(_ sender: NSMenuItem) {
        guard !model.busy, window?.attachedSheet == nil, Page.allCases.indices.contains(sender.tag) else { return }
        model.page = Page.allCases[sender.tag]
    }
    @objc func refresh() { model.refresh() }
    @objc func undo() { model.undo() }
    @objc func recall(_ sender: NSMenuItem) {
        if window?.attachedSheet == nil && model.scenes.indices.contains(sender.tag) {
            model.applyScene(model.scenes[sender.tag])
        }
    }

    @objc func nudge(_ sender: NSMenuItem) { model.adjust("brightness", sender.tag, relative: true) }

    private func configureMenu() {
        let bar = NSMenu()
        func submenu(_ title: String) -> NSMenu {
            let item = NSMenuItem()
            item.submenu = NSMenu(title: title)
            bar.addItem(item)
            return item.submenu!
        }
        let app = submenu("Dayglass")
        app.addItem(
            withTitle: "About Dayglass", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
            keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "Hide Dayglass", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: "Quit Dayglass", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let edit = submenu("Edit")
        edit.addItem(withTitle: "Undo picture change", action: #selector(undo), keyEquivalent: "z").target = self
        for (name, action, key) in [
            ("Cut", "cut:", "x"), ("Copy", "copy:", "c"), ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a"),
        ] {
            edit.addItem(withTitle: name, action: NSSelectorFromString(action), keyEquivalent: key)
        }
        let menu = submenu("Display")
        menu.addItem(withTitle: "Refresh", action: #selector(refresh), keyEquivalent: "r").target = self
        for (title, key, step) in [("Brighter", "]", 5), ("Dimmer", "[", -5)] {
            let item = menu.addItem(withTitle: title, action: #selector(nudge(_:)), keyEquivalent: key)
            item.target = self
            item.tag = step
        }
        menu.addItem(.separator())
        for (index, scene) in model.scenes.prefix(4).enumerated() {
            let item = menu.addItem(
                withTitle: scene.name, action: #selector(recall(_:)), keyEquivalent: String(index + 1))
            item.tag = index
            item.target = self
        }
        let windows = submenu("Window")
        windows.addItem(withTitle: "Overview", action: #selector(overview), keyEquivalent: "0").target = self
        for (index, page) in Page.allCases.enumerated() {
            let tab = windows.addItem(
                withTitle: page.rawValue, action: #selector(navigate(_:)), keyEquivalent: String(index + 1))
            tab.keyEquivalentModifierMask = [.command, .option]
            tab.target = self
            tab.tag = index
        }
        windows.addItem(.separator())
        windows.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        NSApp.windowsMenu = windows
        NSApp.mainMenu = bar
    }
}
