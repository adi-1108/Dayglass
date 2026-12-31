import Foundation

@main @MainActor enum SessionChecks {
    static func main() throws {
        _ = blood_thread_enter()
        defer { blood_thread_leave() }
        let api = Simulated()
        let server = PanelSession(api: api)
        let first = try api.devices()[0]
        let mode = PanelRequest(.write, id: first.id, uid: first.uid, key: "displayModeNumber", value: "2")
        if CommandLine.arguments.contains("--lifecycle") {
            let events = Simulated()
            let session = PanelSession(api: events)
            _ = session.answer(try JSONEncoder().encode(PanelRequest(.devices)))
            _ = session.answer(try JSONEncoder().encode(mode))
            precondition(events.began == [first.id] && events.finished.isEmpty)
            try session.disconnected()
            precondition(events.finished == [first.id])
            _ = session.answer(try JSONEncoder().encode(mode))
            _ = session.answer(try JSONEncoder().encode(PanelRequest(.finish)))
            precondition(events.began.count == 2 && events.finished.count == 2)
            _ = session.answer(try JSONEncoder().encode(PanelRequest(.quit)))
            precondition(session.quit)
            print("PASS · Live preview checkpoint lifecycle and quit request")
            return
        }
        func run(_ command: PanelRequest) throws -> PanelReply {
            try JSONDecoder().decode(PanelReply.self, from: server.answer(JSONEncoder().encode(command)))
        }
        let listing = try run(PanelRequest(.devices))
        precondition(listing.devices?.count == 2)
        let old = try run(PanelRequest(.write, id: first.id, uid: "stale", key: "brightness", value: "0.7"))
        precondition(old.error != nil && api.writes.isEmpty)
        let level = try run(PanelRequest(.read, id: first.id, key: "brightness"))
        precondition(level.text == "0.57")
        _ = try run(mode)
        precondition(server.previewing && api.values["displayModeNumber"] == "2")
        try server.disconnected()
        precondition(!server.previewing && api.values["displayModeNumber"] == "1")
        _ = try run(mode)
        _ = try run(PanelRequest(.finish))
        try server.disconnected()
        precondition(api.values["displayModeNumber"] == "2")
        print("PASS · Session discovery, stale target rejection, interrupted preview and explicit confirmation")
    }
}
