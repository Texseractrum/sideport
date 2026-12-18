import AppKit
import Foundation
import Network

struct Problem: LocalizedError, CustomStringConvertible {
    var description: String
    init(_ text: String) { description = text }
    var errorDescription: String? { description }
}
#if SIDEPORT_TESTING
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(
        "sideport-tests-\(UUID().uuidString)", isDirectory: true)
#else
    // Prefer Sideport. Only pre-rename installations may have a ScreenHop folder instead.
    let root: URL = {
        let fm = FileManager.default
        let support = fm.homeDirectoryForCurrentUser.appendingPathComponent(
            "Library/Application Support", isDirectory: true)
        let destination = support.appendingPathComponent("Sideport", isDirectory: true)
        let previous = support.appendingPathComponent("ScreenHop", isDirectory: true)
        if !fm.fileExists(atPath: destination.path) && fm.fileExists(atPath: previous.path) {
            return previous
        }
        return destination
    }()
#endif
let devicesFile = root.appendingPathComponent("devices.json")
let agentFile = root.appendingPathComponent("agent.json")
let hostKeys = root.appendingPathComponent("known_hosts")
let screenSharing = URL(fileURLWithPath: "/System/Applications/Utilities/Screen Sharing.app")
func safeID(_ text: String) -> Bool {
    text.range(of: #"^[a-z][a-z0-9-]{0,47}$"#, options: .regularExpression) != nil && !text.contains("\n")
}
func safeHost(_ s: String) -> Bool {
    guard !s.isEmpty, s.utf8.count < 254, !s.contains("\n"), !s.contains("\r") else { return false }
    return s.split(separator: ".", omittingEmptySubsequences: false).allSatisfy {
        $0.range(of: #"^[A-Za-z0-9](?:[a-zA-Z0-9-]{0,61}[A-Za-z0-9])?$"#, options: .regularExpression) != nil
    }
}
func trimmed(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }
func savePrivate(_ data: Data, _ url: URL) throws {
    let fm = FileManager.default
    try fm.createDirectory(
        at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
        attributes: [.posixPermissions: 0o700])
    try data.write(to: url, options: .atomic)
    try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
}
struct Device: Identifiable, Codable, Equatable {
    var id: String
    var name: String
    var host: String
    var alternate: String
    var laptop: Bool
    // Missing in v1.0 and therefore optional. Leave authentication to Apple.
    var highPerformance: Bool? = nil
    var prefersHighPerformance: Bool { highPerformance ?? true }
    var endpoints: [String] { [host] + (alternate.isEmpty || host == alternate ? [] : [alternate]) }
    func validate() throws {
        guard safeID(id), name.count <= 55, !trimmed(name).isEmpty,
            name.rangeOfCharacter(from: .controlCharacters) == nil
        else { throw Problem("Use a short device name.") }
        guard endpoints.allSatisfy(safeHost) else {
            throw Problem("Enter a host name or IPv4 address without a port, user name or URL.")
        }
    }
    func file(for address: String) throws -> URL {
        try validate()
        guard endpoints.contains(address) else { throw Problem("Unknown screen address.") }
        let url = root.appendingPathComponent("Connections/\(id)\(address == host ? "" : "-alt").vncloc")
        var destination = URLComponents()
        destination.scheme = "vnc"
        destination.host = address
        if prefersHighPerformance {
            destination.queryItems = [
                URLQueryItem(name: "quality", value: "5"),
                URLQueryItem(name: "numVirtualDisplays", value: "1"),
            ]
        }
        guard let target = destination.string else { throw Problem("Invalid Screen Sharing address.") }
        let data = try PropertyListSerialization.data(
            fromPropertyList: ["URL": target], format: .xml, options: 0)
        if (try? Data(contentsOf: url)) != data { try savePrivate(data, url) }
        return url
    }
    func routeName(_ address: String) -> String {
        if address.hasSuffix(".ts.net") || address.split(separator: ".").first == "100" { return "Tailscale" }
        if address.lowercased().hasSuffix(".local") { return "Local network" }
        return address == host ? "Primary address" : "Backup address"
    }
    func firstAvailable(timeout: Double = 2.6) -> String? {
        for endpoint in endpoints where responds(endpoint, port: 5900, timeout: timeout) { return endpoint }
        return nil
    }
}
func readDevices() throws -> [Device] {
    if !FileManager.default.fileExists(atPath: devicesFile.path) { return [] }
    let list = try JSONDecoder().decode([Device].self, from: Data(contentsOf: devicesFile))
    guard Set(list.map(\.id)).count == list.count else { throw Problem("Duplicate device shortcuts.") }
    for d in list { try d.validate() }
    return list
}
func writeDevices(_ list: [Device]) throws {
    for d in list { try d.validate() }
    guard Set(list.map(\.id)).count == list.count else { throw Problem("That shortcut already exists.") }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    try savePrivate(encoder.encode(list), devicesFile)
}
func device(named id: String) throws -> Device {
    let devices = try readDevices()
    guard
        let d = id.isEmpty
            ? devices.first : devices.first(where: { $0.id == id || $0.name.lowercased() == id.lowercased() })
    else { throw Problem("No matching device. Use sideport list.") }
    return d
}
func responds(_ host: String, port: UInt16, timeout: TimeInterval) -> Bool {
    let ready = DispatchSemaphore(value: 0)
    final class ResultBox: @unchecked Sendable {
        var result = false
        var finished = false
    }
    let box = ResultBox()
    let queue = DispatchQueue(label: "dev.sideport.check")
    let connection = NWConnection(
        host: NWEndpoint.Host(host), port: NWEndpoint.Port(rawValue: port)!, using: .tcp)
    connection.stateUpdateHandler = { state in
        guard !box.finished else { return }
        switch state {
        case .ready: box.result = true
        case .failed, .cancelled: break
        default: return
        }
        box.finished = true
        ready.signal()
    }
    connection.start(queue: queue)
    _ = ready.wait(timeout: .now() + timeout)
    connection.cancel()
    return queue.sync { box.result }
}
func openScreen(file: URL, completion: @escaping (Error?) -> Void) {
    let c = NSWorkspace.OpenConfiguration()
    c.activates = true
    NSWorkspace.shared.open([file], withApplicationAt: screenSharing, configuration: c) { app, error in
        DispatchQueue.main.async { completion(error) }
    }
}
struct Agent: Codable {
    let id: String
    let primary: String
    let backup: String
    let user: String
    let identity: String
    let localName: String
    let model: String
    var addresses: [String] { [primary, backup].filter { !$0.isEmpty } }
    func matches(_ device: Device) -> Bool {
        id == device.id && Set(device.endpoints) == Set(addresses) && addresses.allSatisfy(safeHost)
            && safeHost(localName)
            && user.range(of: #"^[a-z_][a-z0-9_-]{0,31}$"#, options: .regularExpression) != nil
            && model.range(of: #"^Mac[A-Za-z]*[0-9]+,[0-9]+$"#, options: .regularExpression) != nil
            && identity.hasPrefix("/") && !identity.contains("\n")
    }
    static func load(_ device: Device) throws -> Agent {
        guard let agent = try? JSONDecoder().decode(Agent.self, from: Data(contentsOf: agentFile)),
            agent.matches(device), FileManager.default.fileExists(atPath: hostKeys.path)
        else { throw Problem("Agent tools are not paired with this shortcut. Use Apple Screen Sharing.") }
        return agent
    }
}
