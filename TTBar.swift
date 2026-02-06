import AppKit

let ttbarVersion = "1.2.0"

// ── Channel definitions ─────────────────────────────────────────────
// Add a channel by appending a tuple here. That's it.
let channels: [(id: String, label: String, icon: String)] = [
    ("telegram", "Telegram", "paperplane.fill"),
    ("slack",    "Slack",     "number.square.fill"),
]

let validChannelIDs = Set(channels.map { $0.id })

let configDir  = NSString(string: "~/.config/tt").expandingTildeInPath
let configFile = (configDir as NSString).appendingPathComponent("channel")

// ── Icon loaded from ~/.config/tt/icon.png ──────────────────────────
let iconFile = (configDir as NSString).appendingPathComponent("icon.png")

func loadIcon() -> NSImage? {
    guard let img = NSImage(contentsOfFile: iconFile) else { return nil }
    img.isTemplate = true
    img.size = NSSize(width: 16, height: 16)
    return img
}

// Load channel icon: ~/.config/tt/<id>.png if exists, else SF Symbol fallback
func loadChannelIcon(id: String, sfSymbol: String, label: String) -> NSImage? {
    let customPath = (configDir as NSString).appendingPathComponent("\(id).png")
    if let img = NSImage(contentsOfFile: customPath) {
        img.size = NSSize(width: 16, height: 16)
        return img
    }
    if let img = NSImage(systemSymbolName: sfSymbol, accessibilityDescription: label) {
        img.isTemplate = true
        return img
    }
    return nil
}

// ── Single Instance Guard ───────────────────────────────────────────
func enforceSingleInstance() {
    let myPID = ProcessInfo.processInfo.processIdentifier
    let pipe = Pipe()
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
    task.arguments = ["-x", "ttbar"]
    task.standardOutput = pipe
    task.standardError = FileHandle.nullDevice
    try? task.run()
    task.waitUntilExit()

    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    if let output = String(data: data, encoding: .utf8) {
        let pids = output.split(separator: "\n").compactMap { Int32($0) }
        let others = pids.filter { $0 != myPID }
        if !others.isEmpty {
            fputs("ttbar: already running (pid \(others.first!)). Exiting.\n", stderr)
            exit(0)
        }
    }
}

// ── App Delegate ────────────────────────────────────────────────────
class AppDelegate: NSObject, NSApplicationDelegate {
    var statusItem: NSStatusItem!
    var fileSource: DispatchSourceFileSystemObject?

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)

        // Fixed logo icon — always the same regardless of channel
        if let icon = loadIcon() {
            statusItem.button?.image = icon
        }

        // Show menu on press via button action (not auto-attached menu)
        statusItem.button?.target = self
        statusItem.button?.action = #selector(statusBarClicked)

        watchConfigFile()
    }

    // MARK: - Menu (built fresh on every click)

    @objc func statusBarClicked() {
        let menu = buildMenu()
        statusItem.menu = menu
        statusItem.button?.performClick(nil)  // trigger the now-attached menu
        // Detach so next click goes through the action again
        DispatchQueue.main.async { self.statusItem.menu = nil }
    }

    func buildMenu() -> NSMenu {
        let active = readChannel()
        let menu = NSMenu()

        for ch in channels {
            let item = NSMenuItem(title: ch.label, action: #selector(selectChannel(_:)), keyEquivalent: "")
            item.representedObject = ch.id
            item.target = self
            if ch.id == active { item.state = .on }
            item.image = loadChannelIcon(id: ch.id, sfSymbol: ch.icon, label: ch.label)
            menu.addItem(item)
        }

        menu.addItem(.separator())

        let versionItem = NSMenuItem(title: "TTBar v\(ttbarVersion)", action: nil, keyEquivalent: "")
        versionItem.isEnabled = false
        menu.addItem(versionItem)

        menu.addItem(NSMenuItem(title: "Quit TTBar", action: #selector(quit), keyEquivalent: "q"))

        return menu
    }

    // MARK: - Actions

    @objc func selectChannel(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        writeChannel(id)
    }

    @objc func quit() {
        NSApp.terminate(nil)
    }

    // MARK: - Config I/O

    func readChannel() -> String {
        guard let data = FileManager.default.contents(atPath: configFile),
              let raw = String(data: data, encoding: .utf8) else {
            return channels.first?.id ?? "telegram"
        }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || !validChannelIDs.contains(trimmed) {
            return channels.first?.id ?? "telegram"
        }
        return trimmed
    }

    func writeChannel(_ id: String) {
        guard validChannelIDs.contains(id) else { return }

        let fm = FileManager.default
        try? fm.createDirectory(atPath: configDir, withIntermediateDirectories: true)
        try? (id + "\n").write(toFile: configFile, atomically: true, encoding: .utf8)

        // Restrict permissions to owner only (0600)
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: configFile)
    }

    // MARK: - File Watcher

    func watchConfigFile() {
        if !FileManager.default.fileExists(atPath: configFile) {
            writeChannel(channels.first?.id ?? "telegram")
        }

        let fd = open(configFile, O_EVTONLY)
        guard fd >= 0 else { return }

        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .delete, .rename],
            queue: .main
        )

        source.setEventHandler { [weak self] in
            // Menu is built on each click, so no rebuild needed.
            // Just re-watch if file was deleted/renamed.
            let flags = source.data
            if flags.contains(.delete) || flags.contains(.rename) {
                source.cancel()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    self?.watchConfigFile()
                }
            }
        }

        source.setCancelHandler { close(fd) }
        source.resume()
        fileSource = source
    }
}

// ── Main ────────────────────────────────────────────────────────────
if CommandLine.arguments.contains("--version") {
    print("ttbar \(ttbarVersion)")
    exit(0)
}

enforceSingleInstance()

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
