import Foundation

#if !SIDEPORT_TESTING
    #error("Run ./Tests/run.sh to isolate Sideport's settings.")
#endif

private let sample = Device(
    id: "studio", name: "Studio Mac", host: "studio.example", alternate: "192.0.2.10", laptop: false)

private func check(_ passed: Bool, _ message: String) throws {
    if !passed { throw Problem(message) }
}

private func expectRejection(_ description: String, _ operation: () throws -> Void) throws {
    do { try operation() } catch is Problem { return }
    throw Problem("Accepted \(description)")
}

private func testIdentifiers() throws {
    let longestID = String(repeating: "a", count: 48)
    for id in ["a", "studio-2", longestID] {
        try check(safeID(id), "Rejected ID \(id)")
    }
    for id in ["", "2mac", "Mac", "-option", "../mac", "a_b", "mac\n", longestID + "a"] {
        try check(!safeID(id), "Accepted ID \(id.debugDescription)")
    }

    let label = String(repeating: "a", count: 63)
    let longestHost = [label, label, label, String(label.prefix(61))].joined(separator: ".")
    for host in ["Mac-2.local", "192.0.2.1", longestHost] {
        try check(safeHost(host), "Rejected host \(host)")
    }
    for host in [
        "", "-mac", "mac-", "mac..local", "mac.", "vnc://mac", "user@mac", "mac:5900", "mac/path",
        "mac?x", "mac name", "mac\n", "mac\r", label + "a", longestHost + "a",
    ] {
        try check(!safeHost(host), "Accepted host \(host.debugDescription)")
    }
}

private func testDevices() throws {
    try sample.validate()
    var device = sample
    device.alternate = device.host
    try check(device.endpoints == [device.host], "Duplicate endpoint")
    device.alternate = ""
    try check(device.endpoints == [device.host], "Empty backup endpoint")

    let invalid: [(WritableKeyPath<Device, String>, String)] = [
        (\.id, "../mac"), (\.name, "  "), (\.name, "My\nMac"),
        (\.name, String(repeating: "a", count: 56)),
        (\.host, ""), (\.alternate, "user@host"),
    ]
    for (field, value) in invalid {
        var bad = sample
        bad[keyPath: field] = value
        try expectRejection("invalid device field \(field)") { try bad.validate() }
    }
    try expectRejection("an unlisted address") { _ = try sample.file(for: "other.example") }
    try writeDevices([sample])
    try expectRejection("duplicate shortcuts") { try writeDevices([sample, device]) }
    try check(try readDevices() == [sample], "A rejected write changed the saved device")
}

private func testAgent() throws {
    func agent(
        id: String = sample.id, primary: String = sample.host, backup: String = sample.alternate,
        user: String = "tester", identity: String = "/fixture/key", localName: String = "Studio",
        model: String = "Mac14,13"
    ) -> Agent {
        Agent(
            id: id, primary: primary, backup: backup, user: user, identity: identity,
            localName: localName, model: model)
    }
    try check(agent().matches(sample), "Paired agent did not match")
    try check(
        agent(primary: sample.alternate, backup: sample.host).matches(sample), "Route order mattered")
    var unsafe = sample
    unsafe.host = "user@studio.example"
    try check(!agent(primary: unsafe.host).matches(unsafe), "Accepted matching unsafe hosts")
    for bad in [
        agent(id: "other"), agent(backup: ""), agent(primary: "other.example"), agent(user: "-option"),
        agent(identity: "relative"), agent(identity: "/key\n"), agent(localName: "bad name"),
        agent(model: "PC"),
    ] {
        try check(!bad.matches(sample), "Accepted an invalid or mismatched agent")
    }
}

private func testConnections() throws {
    var device = sample
    // Legacy shortcuts omit the flag. Reuse both files to catch stale settings after opting out.
    for mode in [nil, true, false] as [Bool?] {
        device.highPerformance = mode
        let expected = mode == false ? nil : ["numVirtualDisplays=1", "quality=5"]
        for (host, name) in [(device.host, "studio.vncloc"), (device.alternate, "studio-alt.vncloc")] {
            let file = try device.file(for: host)
            try check(
                file.path == root.appendingPathComponent("Connections/\(name)").path,
                "Wrong file for \(host)")
            let data = try Data(contentsOf: file)
            guard
                let plist = try PropertyListSerialization.propertyList(from: data, format: nil)
                    as? [String: String],
                plist.count == 1, let url = plist["URL"], var target = URLComponents(string: url)
            else { throw Problem("Expected a single URL in \(name)") }
            try check(
                target.query?.components(separatedBy: "&").sorted() == expected,
                "Wrong display settings in \(name)")
            target.query = nil
            try check(target.string == "vnc://\(host)", "Unexpected address or credentials in \(name)")
        }
    }
}

@main struct RegressionTests {
    static func run() throws {
        let fm = FileManager.default
        guard root.deletingLastPathComponent().path == fm.temporaryDirectory.path,
            root.lastPathComponent.hasPrefix("sideport-tests-")
        else { throw Problem("Refusing to use a non-test root") }
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }

        try testIdentifiers()
        print("PASS host and shortcut validation")
        try testDevices()
        print("PASS device validation and storage")
        try testAgent()
        print("PASS agent matching")
        try testConnections()
        print("PASS both routes, High Performance defaults, opt-out and credential-free URLs")
    }

    static func main() {
        do { try run() } catch {
            FileHandle.standardError.write(Data("FAIL: \(error)\n".utf8))
            exit(1)
        }
    }
}
