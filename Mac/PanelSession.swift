import AppKit

// The dashboard inherits private pipes from the status process. No notification
// listener, network endpoint, temporary files or persistent helper is needed.
struct PanelRequest: Codable {
    enum Kind: String, Codable { case devices, read, write, finish, reload, quit, measurement }
    let kind: Kind
    let id, uid, key, value: String

    init(_ kind: Kind, id: String = "", uid: String = "", key: String = "", value: String = "") {
        self.kind = kind
        self.id = id
        self.uid = uid
        self.key = key
        self.value = value
    }
}

struct PanelReply: Codable {
    var devices: [Device]?
    var text: String?
    var error: String?
}

@MainActor final class PanelSession {
    private let api: Transport
    private var restore: PanelRequest?
    private var identities: [String: String] = [:]
    var ready: Bool { !identities.isEmpty }
    var previewing: Bool { restore != nil }
    var reload: (() -> Void)?
    var quit = false
    var memory: UInt64?
    var readOnly = false

    init(api: Transport) { self.api = api }

    private func perform(_ r: PanelRequest) throws -> PanelReply {
        switch r.kind {
        case .devices:
            let list = try api.devices()
            identities = Dictionary(uniqueKeysWithValues: list.map { ($0.id, $0.uid) })
            return PanelReply(devices: list)
        case .read: return PanelReply(text: try api.read(r.key, display: r.id))
        case .write:
            guard !readOnly, identities[r.id] == r.uid, !r.uid.isEmpty,
                let n = UInt32(r.id), String(n) == r.id, n > 0
            else {
                throw EngineError(message: "The connected display changed. Refresh and try again.")
            }
            if (r.key == "xdrPreset" || r.key == "displayModeNumber") && restore == nil {
                let old = try api.read(r.key, display: r.id)
                api.beginPreview(r.id)
                restore = PanelRequest(.write, id: r.id, uid: r.uid, key: r.key, value: old)
            }
            try api.write(r.key, value: r.value, display: r.id)
        case .finish:
            if let restore { api.finishPreview(restore.id) }
            restore = nil
        case .reload: reload?()
        case .quit: quit = true
        case .measurement: memory = UInt64(r.value)
        }
        return PanelReply()
    }

    func answer(_ data: Data) -> Data {
        do {
            let command = try JSONDecoder().decode(PanelRequest.self, from: data)
            return try JSONEncoder().encode(perform(command))
        } catch {
            return (try? JSONEncoder().encode(PanelReply(error: error.localizedDescription))) ?? Data("{}".utf8)
        }
    }

    /// If a dashboard crashes mid-preview the surviving owner can still roll back.
    func disconnected() throws {
        guard let old = restore else { return }
        defer { api.finishPreview(old.id) }
        guard let device = try api.devices().first(where: { $0.uid == old.uid }) else {
            throw EngineError(message: "Reconnect the display to restore the previous setting.")
        }
        try api.write(old.key, value: old.value, display: device.id)
        restore = nil
    }
}

@MainActor final class PanelClient: Transport {
    private var identities: [String: String] = [:]
    private let modes = NativeModes()
    private let reference = NativeReference()
    private let light = NativeLight()

    func ask(_ message: PanelRequest) throws -> PanelReply {
        var line = try JSONEncoder().encode(message)
        line.append(10)
        try FileHandle.standardOutput.write(contentsOf: line)
        guard let raw = readLine() else { throw EngineError(message: "Reopen Dayglass to reconnect the controls.") }
        let reply = try JSONDecoder().decode(PanelReply.self, from: Data(raw.utf8))
        if let error = reply.error { throw EngineError(message: error) }
        return reply
    }

    func devices() throws -> [Device] {
        let list = try ask(PanelRequest(.devices)).devices ?? []
        identities = Dictionary(uniqueKeysWithValues: list.map { ($0.id, $0.uid) })
        return list
    }

    func read(_ key: String, display: String) throws -> String {
        guard let id = UInt32(display), identities[display] != nil else {
            throw EngineError(message: "Display disconnected.")
        }
        // Keep heavyweight metadata queries and the nits client in this disposable process.
        switch key {
        case "displayModeNumber", "displayModeList", "refreshRate", "hiDPI", "resolution":
            return try modes.read(key, id: id)
        case "xdrPreset", "xdrPresetList": return try reference.read(key, id: id)
        case "brightnessNits": return try light.read(key, id: id)
        default: return try ask(PanelRequest(.read, id: display, key: key)).text ?? ""
        }
    }

    func write(_ key: String, value: String, display: String) throws {
        _ = try ask(PanelRequest(.write, id: display, uid: identities[display] ?? "", key: key, value: value))
    }

    func finishTrial() { _ = try? ask(PanelRequest(.finish)) }
    func libraryChanged() { _ = try? ask(PanelRequest(.reload)) }
}
