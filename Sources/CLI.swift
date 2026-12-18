import AppKit
import Foundation

let help = """
    Sideport · Remote Macs
      sideport list                    Show saved device names and IDs
      sideport status [id]             Check Apple Screen Sharing
      sideport file [id]               Print a .vncloc for Screen Sharing
      sideport connect [id]            Open Apple's Screen Sharing
      sideport check <id>              Check desktop lock and Aside browser profile
      sideport browser <id>            Run Aside browser JavaScript from stdin
      sideport computer <id>           Run one Aside computer-use call from stdin
      sideport ask <id>                Send a guarded Aside task via stdin
      sideport mcp-browser <id>        Serve the laptop's browser MCP on stdio
      sideport mcp-computer <id>       Serve the laptop's native MCP on stdio
    Use the same MCP process for a sequence of calls. No arbitrary SSH targets or passwords.
    """
func complain(_ text: String) { FileHandle.standardError.write(Data((text + "\n").utf8)) }
func sshProcess(_ dev: Device, _ operation: String) throws -> Process {
    let a = try Agent.load(dev)
    guard let address = a.addresses.first(where: { responds($0, port: 22, timeout: 2.5) }) else {
        throw Problem("No private connection to \(dev.name). Check power, Wi-Fi and Tailscale.")
    }
    let command: String
    switch operation {
    case "check":
        command = #"""
            info=$(/usr/sbin/ioreg -n Root -d1 | /usr/bin/grep -oE '(CGSSessionScreenIsLocked|kCGSSessionOnConsoleKey|kCGSessionLoginDoneKey)"=(Yes|No)')
            case "$info" in *'CGSSessionScreenIsLocked"=Yes'*) echo 'Desktop: locked' ;; *'kCGSessionLoginDoneKey"=Yes'*) echo 'Desktop: signed in' ;; *) echo 'Desktop: lock state unknown' ;; esac
            "$HOME/.local/bin/aside" host profiles --host local | /usr/bin/awk 'NR==2 { print "Browser: " $NF; found=1; exit } END {if (!found) print "Browser: unknown"}'
            """#
    case "browser":
        command = #"exec "$HOME/.local/bin/aside" repl --host local --title 'Sideport browser' --file -"#
    case "ask":
        command =
            #"task=$(/bin/cat); [ -n "$task" ] || exit 64; exec "$HOME/.local/bin/aside" exec --host local --permission guard --title 'Sideport task' -- "$task""#
    case "computer", "mcp-computer":
        command = #"exec "$HOME/.local/bin/aside" mcp --host local --computer-use"#
    case "mcp-browser": command = #"exec "$HOME/.local/bin/aside" mcp --host local"#
    default: throw Problem("Unknown command. Use sideport help.")
    }
    // This is the only remote shell text. Input is sent on stdin, not interpolated.
    let guardCommand = """
        [ "$(/usr/sbin/scutil --get LocalHostName)" = '\(a.localName)' ] && [ "$(/usr/sbin/sysctl -n hw.model)" = '\(a.model)' ] && [ "$(/usr/bin/id -un)" = '\(a.user)' ] || { echo 'Wrong Mac. Stopping.' >&2; exit 77; }
        export NO_UPDATE_NOTIFIER=1
        [ -x "$HOME/.local/bin/aside" ] || { echo 'Aside CLI not installed.' >&2; exit 69; }
        """
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/ssh")
    p.arguments = [
        "-T", "-F", "/dev/null", "-o", "HostKeyAlias=\(a.primary)", "-o",
        "UserKnownHostsFile=\"\(hostKeys.path)\"", "-o", "GlobalKnownHostsFile=/dev/null", "-o",
        "StrictHostKeyChecking=yes", "-o", "BatchMode=yes", "-o", "UpdateHostKeys=no", "-o",
        "ConnectionAttempts=1", "-o", "ConnectTimeout=7", "-o", "ServerAliveInterval=20", "-o",
        "ServerAliveCountMax=3", "-o", "IdentitiesOnly=yes", "-i", a.identity, "-o", "ForwardAgent=no", "-o",
        "ForwardX11=no", "-o", "ClearAllForwardings=yes", "\(a.user)@\(address)",
        guardCommand + "\n" + command,
    ]
    return p
}
func callComputer(_ process: Process) throws {
    guard isatty(STDIN_FILENO) == 0,
        let script = String(data: FileHandle.standardInput.readDataToEndOfFile(), encoding: .utf8),
        !trimmed(script).isEmpty
    else {
        throw Problem(
            "Pipe one computer-use JavaScript call on stdin, or use mcp-computer for a persistent session.")
    }
    let input = Pipe()
    let output = Pipe()
    process.standardInput = input
    process.standardOutput = output
    try process.run()
    let sink = input.fileHandleForWriting
    defer {
        try? sink.close()
        if process.isRunning { process.terminate() }
    }
    let timer = DispatchWorkItem { if process.isRunning { process.terminate() } }
    DispatchQueue.global().asyncAfter(deadline: .now() + 155, execute: timer)
    defer { timer.cancel() }
    func send(_ id: Int?, _ method: String, _ params: [String: Any]) throws {
        var data: [String: Any] = ["jsonrpc": "2.0", "method": method, "params": params]
        if let id { data["id"] = id }
        try sink.write(contentsOf: JSONSerialization.data(withJSONObject: data) + Data([10]))
    }
    var pending = Data()
    func receive(_ id: Int) throws -> [String: Any] {
        while true {
            if let i = pending.firstIndex(of: 10) {
                let line = Data(pending[..<i])
                pending.removeSubrange(...i)
                guard let msg = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                    msg["id"] as? Int == id
                else { continue }
                guard let result = msg["result"] as? [String: Any] else {
                    throw Problem(
                        (msg["error"] as? [String: Any])?["message"] as? String ?? "MCP request failed.")
                }
                return result
            }
            let chunk = output.fileHandleForReading.availableData
            guard !chunk.isEmpty else {
                throw Problem("Computer session ended without a result. Check the laptop before retrying.")
            }
            pending.append(chunk)
            guard pending.count < 64 * 1024 * 1024 else {
                throw Problem("Response too large. Use a persistent MCP session.")
            }
        }
    }
    try send(
        1, "initialize",
        [
            "protocolVersion": "2025-06-18", "capabilities": [String: String](),
            "clientInfo": ["name": "Sideport", "version": "1.2"],
        ])
    _ = try receive(1)
    try send(nil, "notifications/initialized", [:])
    try send(
        2, "tools/call",
        ["name": "repl", "arguments": ["code": script, "agent": "other", "title": "Sideport computer use"]])
    let r = try receive(2)
    for item in r["content"] as? [[String: Any]] ?? [] {
        if let text = item["text"] as? String {
            print(text)
        } else if item["type"] as? String == "image", let s = item["data"] as? String,
            let data = Data(base64Encoded: s)
        {
            let ext = (item["mimeType"] as? String) == "image/png" ? "png" : "jpg"
            let path = FileManager.default.temporaryDirectory.appendingPathComponent(
                "Sideport-\(UUID().uuidString).\(ext)")
            try savePrivate(data, path)
            print("Screenshot: \(path.path)")
        }
    }
    try? sink.close()
    process.waitUntilExit()
    if r["isError"] as? Bool == true { throw Problem("The remote app did not complete the request.") }
}
@main struct CLI {
    static func main() {
        signal(SIGPIPE, SIG_IGN)
        do {
            let args = Array(CommandLine.arguments.dropFirst())
            let op = args.first ?? "help"
            if ["-h", "--help", "help"].contains(op) {
                print(help)
                return
            }
            if op == "list" {
                for dev in try readDevices() {
                    print(
                        "\(dev.id)\t\(dev.name)\t\(dev.host)\t\((try? Agent.load(dev)) != nil ? "screen + agent":"screen")"
                    )
                }
                return
            }
            guard args.count <= 2 else {
                throw Problem("Use one saved device ID. Pass tasks and scripts on standard input.")
            }
            if !["file", "status", "connect"].contains(op) && args.count < 2 {
                throw Problem("Specify a device ID. Use sideport list.")
            }
            let dev = try device(named: args.count == 2 ? args[1] : "")
            if ["file", "status", "connect"].contains(op) {
                let online = dev.firstAvailable()
                if op == "status" {
                    guard let host = online else {
                        throw Problem("\(dev.name): Screen Sharing did not respond.")
                    }
                    print("\(dev.name): Screen Sharing reachable via \(dev.routeName(host)) (\(host))")
                    return
                }
                let url = try dev.file(for: online ?? dev.host)
                if op == "file" {
                    print(url.path)
                    return
                }
                openScreen(file: url) { error in
                    if let error {
                        complain(error.localizedDescription)
                        exit(1)
                    }
                    print("Opened Screen Sharing for \(dev.name). Check the window for login or lock state.")
                    exit(0)
                }
                RunLoop.main.run()
                return
            }
            if ["ask", "browser"].contains(op) && isatty(STDIN_FILENO) != 0 {
                throw Problem("Pipe the task or script on standard input.")
            }
            let p = try sshProcess(dev, op)
            if op == "computer" {
                try callComputer(p)
                return
            }
            if op == "check" { p.standardInput = FileHandle.nullDevice }
            try p.run()
            p.waitUntilExit()
            exit(p.terminationStatus)
        } catch {
            complain(error.localizedDescription)
            exit(1)
        }
    }
}
