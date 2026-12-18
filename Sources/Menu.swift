import AppKit
import ServiceManagement
import SwiftUI

typealias LocalState<Value> = SwiftUI.State<Value>

@MainActor final class Library: ObservableObject {
    @Published var devices: [Device] = []
    @Published var online: [String: String] = [:]
    @Published var error = ""
    @Published var status = ""
    @Published var checking = false
    @Published var atLogin = SMAppService.mainApp.status == .enabled
    var generation = UUID()
    var close: (() -> Void)?
    var manage: (() -> Void)?
    func refresh() {
        do {
            devices = try readDevices()
            error = ""
        } catch {
            self.error = error.localizedDescription
            return
        }
        generation = UUID()
        let marker = generation
        atLogin = SMAppService.mainApp.status == .enabled
        online = [:]
        for d in devices {
            Task {
                let route = await Task.detached(priority: .utility) { d.firstAvailable(timeout: 2.3) ?? "" }
                    .value
                if marker == generation { online[d.id] = route }
            }
        }
    }
    func connect(_ d: Device, to override: String? = nil) {
        error = ""
        Task {
            var address = override ?? online[d.id]
            if address == nil { address = await Task.detached { d.firstAvailable() }.value }
            let destination = (address?.isEmpty == false ? address : nil) ?? d.host
            do {
                let url = try d.file(for: destination)
                openScreen(file: url) { [self] err in
                    if let err {
                        self.error = err.localizedDescription
                        self.manage?()
                    } else {
                        self.close?()
                    }
                }
            } catch { self.error = error.localizedDescription }
        }
    }
    func copy(_ value: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
    }
    func save(_ d: Device, first: Bool = false) throws {
        var list = devices.filter { $0.id != d.id }
        list.insert(d, at: first ? 0 : devices.firstIndex(where: { $0.id == d.id }) ?? list.count)
        try writeDevices(list)
        for address in d.endpoints { _ = try d.file(for: address) }
        refresh()
    }
    func remove(_ d: Device) {
        do {
            try writeDevices(devices.filter { $0.id != d.id })
            refresh()
        } catch { self.error = error.localizedDescription }
    }
    func login() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
            atLogin = SMAppService.mainApp.status == .enabled
            if SMAppService.mainApp.status == .requiresApproval {
                SMAppService.openSystemSettingsLoginItems()
            }
        } catch { self.error = error.localizedDescription }
    }
    func check(_ d: Device) {
        guard !checking else { return }
        checking = true
        status = "Checking \(d.name)…"
        let command = Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/sideport-cli")
        Task {
            let result = await Task.detached(priority: .utility) { () -> String in
                let p = Process()
                let pipe = Pipe()
                p.executableURL = command
                p.arguments = ["check", d.id]
                p.standardOutput = pipe
                p.standardError = pipe
                p.standardInput = FileHandle.nullDevice
                do { try p.run() } catch { return error.localizedDescription }
                let limit = DispatchWorkItem { if p.isRunning { p.terminate() } }
                DispatchQueue.global().asyncAfter(deadline: .now() + 18, execute: limit)
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                limit.cancel()
                let text = trimmed(String(decoding: data, as: UTF8.self))
                guard p.terminationStatus == 0 && !text.isEmpty else {
                    return "Can’t reach the agent. Check the Mac and Tailscale."
                }
                return text.split(separator: "\n").filter {
                    $0.hasPrefix("Browser:") || $0.hasPrefix("Desktop:")
                }.joined(separator: "\n")
            }.value
            status = result.isEmpty ? "Check the MacBook’s connection." : result
            checking = false
        }
    }
}
struct DeviceEditor: View {
    @ObservedObject var library: Library
    @LocalState var device: Device
    let dismiss: () -> Void
    @LocalState var message = ""
    @LocalState var deleting = false
    var isNew: Bool { device.id.isEmpty }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(isNew ? "Add a device" : "Edit device").font(.headline)
            VStack(alignment: .leading, spacing: 6) {
                Text("Name").font(.subheadline.weight(.medium))
                TextField("Studio Mac", text: $device.name)
                Text("Screen Sharing address").font(.subheadline.weight(.medium))
                TextField("studio.local", text: $device.host)
                Text("Backup address (optional)").font(.subheadline.weight(.medium))
                TextField("Tailscale name or IP", text: $device.alternate)
            }.textFieldStyle(.roundedBorder)
            Picker("Device", selection: $device.laptop) {
                Text("MacBook").tag(true)
                Text("Desktop").tag(false)
            }.pickerStyle(.segmented)
            Toggle(
                "High Performance",
                isOn: Binding(get: { device.prefersHighPerformance }, set: { device.highPerformance = $0 })
            ).toggleStyle(.switch).controlSize(.small)
            Text(
                device.prefersHighPerformance
                    ? "Connect directly with one virtual display."
                    : "Let Screen Sharing ask which mode to use."
            ).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if !message.isEmpty {
                Text(message).font(.caption).foregroundStyle(.red).fixedSize(
                    horizontal: false, vertical: true)
            }
            if deleting {
                Text("Remove this shortcut? The Mac won’t change.").font(.callout)
                HStack {
                    Button("Keep") { deleting = false }
                    Spacer()
                    Button("Remove", role: .destructive) {
                        library.remove(device)
                        dismiss()
                    }
                }
            } else {
                HStack {
                    if !isNew {
                        Button(role: .destructive) {
                            deleting = true
                        } label: {
                            Image(systemName: "trash")
                        }.help("Remove shortcut")
                    }
                    Spacer()
                    Button("Cancel", action: dismiss).keyboardShortcut(.cancelAction)
                    Button("Save") {
                        do {
                            var d = device
                            d.name = trimmed(d.name)
                            d.host = trimmed(d.host)
                            d.alternate = trimmed(d.alternate)
                            if isNew {
                                let slug = d.name.lowercased().replacingOccurrences(
                                    of: "[^a-z0-9]+", with: "-", options: .regularExpression
                                ).trimmingCharacters(in: CharacterSet(charactersIn: "-"))
                                let proposed = String(slug.prefix(38))
                                d.id = safeID(proposed) ? proposed : "device"
                                if library.devices.contains(where: { $0.id == d.id }) {
                                    d.id += "-" + String(UUID().uuidString.prefix(5)).lowercased()
                                }
                            }
                            try library.save(d)
                            dismiss()
                        } catch { message = error.localizedDescription }
                    }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                }
            }
        }.padding(17)
    }
}
struct AgentView: View {
    @ObservedObject var library: Library
    let device: Device
    let dismiss: () -> Void
    @LocalState var copied = ""
    func row(_ title: String, _ cmd: String, _ icon: String) -> some View {
        Button {
            let path = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
                ".local/bin/sideport"
            ).path
            library.copy("\(path) \(cmd) \(device.id)")
            copied = cmd
        } label: {
            HStack(spacing: 9) {
                Image(systemName: icon).frame(width: 18).foregroundStyle(.secondary)
                Text(title)
                Spacer()
                Image(systemName: copied == cmd ? "checkmark" : "doc.on.doc").foregroundStyle(
                    Color.accentColor)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).help("Copy command")
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Button(action: dismiss) { Image(systemName: "chevron.left") }.buttonStyle(.plain).help("Back")
                Text("Agent access").font(.headline)
                Spacer()
                Button {
                    library.check(device)
                } label: {
                    Image(systemName: "arrow.clockwise")
                }.buttonStyle(.plain).disabled(library.checking).help("Check again")
            }
            Text(device.name).font(.title3.weight(.semibold))
            Text(library.status).font(.callout).foregroundStyle(.secondary).fixedSize(
                horizontal: false, vertical: true)
            if library.status.contains("Desktop: locked") {
                Text("Unlock the Mac to use native apps.").font(.callout)
            }
            if library.status.contains("disconnected") {
                Text("Open an Aside window on this Mac to reconnect the browser.").font(.callout).fixedSize(
                    horizontal: false, vertical: true)
            }
            Divider()
            Text("Copy an MCP command").foregroundStyle(.secondary).font(.subheadline)
            row("Browser tools", "mcp-browser", "safari")
            row("Computer use", "mcp-computer", "cursorarrow.click.2")
            Divider()
            Button("Connect to screen") { library.connect(device) }.buttonStyle(.borderedProminent)
        }.padding(17).onAppear { library.check(device) }
    }
}
struct Home: View {
    @ObservedObject var library: Library
    var manager = false
    @LocalState private var edit: Device?
    @LocalState private var agent: Device?
    func row(_ d: Device) -> some View {
        let route = library.online[d.id]
        let ready = route?.isEmpty == false
        return HStack(spacing: 10) {
            Image(systemName: d.laptop ? "laptopcomputer" : "desktopcomputer").font(
                .system(size: 26, weight: .medium)
            ).foregroundStyle(.primary).frame(width: 38)
            VStack(alignment: .leading, spacing: 4) {
                Text(d.name).font(.system(size: 14, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                HStack(spacing: 5) {
                    Circle().fill(ready ? Color.green : Color.secondary.opacity(0.5)).frame(
                        width: 7, height: 7)
                    Text(ready ? d.routeName(route!) : (route == nil ? "Checking…" : "Not responding")).font(
                        .system(size: 12)
                    ).foregroundStyle(.secondary).lineLimit(1)
                }
            }.frame(maxWidth: .infinity, alignment: .leading).help(d.host)
            Button("Connect") { library.connect(d) }.buttonStyle(.borderedProminent).controlSize(.regular)
                .help(
                    d.prefersHighPerformance
                        ? "Connect to \(d.name) in High Performance" : "Open \(d.name) in Screen Sharing")
            Menu {
                ForEach(d.endpoints, id: \.self) { e in
                    Button("Connect via \(d.routeName(e))") { library.connect(d, to: e) }
                }
                Divider()
                if (try? Agent.load(d)) != nil { Button("Agent access…") { agent = d } }
                Button("Copy connection command") { library.copy("~/.local/bin/sideport connect \(d.id)") }
                Button("Edit device…") { edit = d }
                if library.devices.first?.id != d.id {
                    Button("Use for Option-click") {
                        do { try library.save(d, first: true) } catch {
                            library.error = error.localizedDescription
                        }
                    }
                }
            } label: {
                Image(systemName: "ellipsis.circle").font(.system(size: 15))
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("Device options")
        }.padding(.horizontal, 16).frame(height: 67)
    }
    @ViewBuilder var list: some View {
        VStack(spacing: 0) {
            ForEach(library.devices) { d in
                if d.id != library.devices.first?.id { Divider().padding(.leading, 64) }
                row(d)
            }
        }
    }
    func add() { edit = Device(id: "", name: "", host: "", alternate: "", laptop: false) }
    var body: some View {
        VStack(spacing: 0) {
            if let d = edit {
                DeviceEditor(library: library, device: d, dismiss: { edit = nil })
            } else if let d = agent {
                AgentView(library: library, device: d, dismiss: { agent = nil })
            } else {
                HStack(spacing: 15) {
                    Text(manager ? "Remote devices" : "Sideport").font(.system(size: 14, weight: .semibold))
                    Spacer()
                    Button(action: add) { Image(systemName: "plus").font(.system(size: 14, weight: .medium)) }
                        .buttonStyle(.plain).help("Add a device")
                    Menu {
                        Button("Refresh devices") { library.refresh() }
                        if !manager { Button("Manage devices…") { library.manage?() } }
                        Button {
                            library.login()
                        } label: {
                            if library.atLogin {
                                Label("Launch at login", systemImage: "checkmark")
                            } else {
                                Text("Launch at login")
                            }
                        }
                        Divider()
                        Button("Quit Sideport") { NSApp.terminate(nil) }.keyboardShortcut("q")
                    } label: {
                        Image(systemName: "gearshape").font(.system(size: 15))
                    }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("Settings")
                }.padding(.horizontal, 17).frame(height: 41)
                Divider().padding(.horizontal, 14)
                if library.devices.isEmpty {
                    Button("Add your first Mac…", action: add).padding(20)
                } else if library.devices.count > 5 {
                    ScrollView { list }.frame(height: 338)
                } else {
                    list
                }
                if let d = library.devices.first(where: { (try? Agent.load($0)) != nil }) {
                    Divider().padding(.horizontal, 14)
                    Button {
                        agent = d
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "terminal").font(.system(size: 13))
                            Text("Agent access").font(.system(size: 13))
                            Spacer()
                            Image(systemName: "chevron.right").font(.system(size: 11, weight: .medium))
                        }.foregroundStyle(.secondary).padding(.horizontal, 18).frame(height: 39).contentShape(
                            Rectangle())
                    }.buttonStyle(.plain).help("Check \(d.name) and copy agent commands")
                }
                if manager, let first = library.devices.first {
                    Divider()
                    HStack(spacing: 8) {
                        Image(systemName: "option")
                        Text("Option-click the menu bar icon to connect to \(first.name) directly.")
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer()
                    }.font(.callout).foregroundStyle(.secondary).padding(16)
                }
            }
            if !library.error.isEmpty {
                Text(library.error).font(.callout).foregroundStyle(.red).fixedSize(
                    horizontal: false, vertical: true
                ).padding(12)
            }
        }.frame(width: manager ? 376 : 338).fixedSize(horizontal: true, vertical: true)
    }
}
@MainActor final class MenuDelegate: NSObject, NSApplicationDelegate {
    let library = Library()
    var button: NSStatusItem!
    let pop = NSPopover()
    var manager: NSWindow?
    func applicationDidFinishLaunching(_ note: Notification) {
        button = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let b = button.button {
            let icon =
                NSImage(systemSymbolName: "cursorarrow.on.square", accessibilityDescription: "Sideport")
                ?? NSImage(systemSymbolName: "display", accessibilityDescription: "Sideport")
            icon?.isTemplate = true
            b.image = icon
            b.target = self
            b.action = #selector(pressed)
            b.toolTip = "Sideport · Option-click to connect"
            b.setAccessibilityLabel("Sideport")
        }
        library.close = { [weak self] in
            self?.pop.performClose(nil)
            self?.manager?.orderOut(nil)
        }
        library.manage = { [weak self] in self?.showManager() }
        pop.behavior = .transient
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        if !version.isEmpty {
            UserDefaults.standard.set(version, forKey: "lastStartedVersion")
            UserDefaults.standard.set(Bundle.main.bundleURL.lastPathComponent, forKey: "lastStartedBundle")
            if let list = try? readDevices() {
                for device in list {
                    for endpoint in device.endpoints { _ = try? device.file(for: endpoint) }
                }
            }
        }
        if !UserDefaults.standard.bool(forKey: "didWelcome") {
            UserDefaults.standard.set(true, forKey: "didWelcome")
            showManager()
        }
    }
    @objc func pressed() {
        if NSEvent.modifierFlags.contains(.option), let list = try? readDevices(), let first = list.first {
            library.online = [:]
            library.connect(first)
            return
        }
        if pop.isShown {
            pop.performClose(nil)
            return
        }
        guard let b = button.button else { return }
        manager?.orderOut(nil)
        library.refresh()
        let controller = NSHostingController(rootView: Home(library: library))
        controller.sizingOptions = [.preferredContentSize]
        pop.contentViewController = controller
        pop.contentSize = controller.view.fittingSize
        pop.show(relativeTo: b.bounds, of: b, preferredEdge: .minY)
        pop.contentViewController?.view.window?.makeKey()
    }
    func showManager() {
        pop.performClose(nil)
        library.refresh()
        if manager == nil {
            let host = NSHostingController(rootView: Home(library: library, manager: true))
            host.sizingOptions = [.preferredContentSize, .minSize, .maxSize]
            let w = NSWindow(contentViewController: host)
            w.styleMask = [.titled, .closable, .miniaturizable]
            w.title = "Sideport"
            w.isReleasedWhenClosed = false
            w.setContentSize(host.view.fittingSize)
            w.center()
            manager = w
        }
        manager?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showManager()
        return true
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
@main struct Sideport {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = MenuDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
        withExtendedLifetime(delegate) {}
    }
}
