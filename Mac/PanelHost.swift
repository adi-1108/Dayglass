import AppKit

extension Delegate {
    func notifyPanel() {
        guard let panel, panel.isRunning, session?.ready == true else { return }
        _ = kill(panel.processIdentifier, SIGUSR1)
    }

    func quitAfterPanel() {
        RunLoop.main.perform(inModes: [.common]) {
            MainActor.assumeIsolated { NSApp.terminate(nil) }
        }
    }

    @objc func openWindow() {
        if let panel {
            if let app = NSRunningApplication(processIdentifier: panel.processIdentifier) { app.activate() }
            return
        }
        guard let url = Bundle.main.executableURL else { return }
        let task = Process()
        task.executableURL = url
        task.arguments = [measure ? "--measure-panel" : "--panel"]
        let requests = Pipe()
        let replies = Pipe()
        task.standardInput = replies
        task.standardOutput = requests
        let session = PanelSession(api: displays)
        session.readOnly = measure
        session.reload = { [weak model] in model?.reloadLibrary() }
        self.session = session
        let reader = requests.fileHandleForReading
        let writer = replies.fileHandleForWriting
        reader.readabilityHandler = { [weak self] handle in
            let bytes = handle.availableData
            if bytes.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            DispatchQueue.main.async {
                guard let self, self.session === session else { return }
                self.inbox.append(bytes)
                while let end = self.inbox.firstIndex(of: 10) {
                    let measuring = self.measure && session.memory == nil
                    var line = session.answer(self.inbox[..<end])
                    self.inbox.removeSubrange(...end)
                    line.append(10)
                    try? writer.write(contentsOf: line)
                    if measuring && session.memory != nil { self.notifyPanel() }
                }
            }
        }
        task.terminationHandler = { [weak self] child in
            DispatchQueue.main.async {
                reader.readabilityHandler = nil
                try? reader.close()
                try? writer.close()
                guard let self else { return }
                self.panel = nil
                self.inbox = Data()
                self.session = nil
                do { try session.disconnected() } catch { self.model.issue = error.localizedDescription }
                if self.measure {
                    guard child.terminationStatus == 0, let measured = session.memory else { exit(2) }
                    Task { await self.reportClosed(panel: measured) }
                } else if session.quit {
                    self.quitAfterPanel()
                } else if child.terminationStatus != 0 {
                    self.model.issue = "The dashboard closed unexpectedly. You can open it again."
                }
            }
        }
        do {
            try task.run()
            panel = task
        } catch {
            reader.readabilityHandler = nil
            self.session = nil
            model.issue = error.localizedDescription
            if measure { exit(2) }
        }
    }
}
