import AppKit
import Security

let ttbarVersion = "2.0.0"

// ── Channel definitions ─────────────────────────────────────────────
let channels: [(id: String, label: String, icon: String)] = [
    ("telegram", "Telegram", "paperplane.fill"),
    ("slack",    "Slack",     "number.square.fill"),
]

let validChannelIDs = Set(channels.map { $0.id })

let configDir  = NSString(string: "~/.config/tt").expandingTildeInPath
let configFile = (configDir as NSString).appendingPathComponent("channel")

// ── Keychain Helper ─────────────────────────────────────────────────
struct KeychainHelper {
    static let service = "com.m4x.ttbar"

    static func save(key: String, value: String) -> Bool {
        guard let data = value.data(using: .utf8) else { return false }
        delete(key: key)
        let query: [String: Any] = [
            kSecClass as String:       kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecValueData as String:   data,
        ]
        let status = SecItemAdd(query as CFDictionary, nil)
        return status == errSecSuccess
    }

    static func read(key: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String:       kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String:  true,
            kSecMatchLimit as String:  kSecMatchLimitOne,
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    static func delete(key: String) -> Bool {
        let query: [String: Any] = [
            kSecClass as String:       kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
        let status = SecItemDelete(query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }
}

// ── Icon loading (bundle resources first, then ~/.config/tt/) ───────
func loadIcon() -> NSImage? {
    // Try bundle resources first
    if let resourcePath = Bundle.main.resourcePath {
        let bundleIcon = (resourcePath as NSString).appendingPathComponent("icon.png")
        if let img = NSImage(contentsOfFile: bundleIcon) {
            img.isTemplate = true
            img.size = NSSize(width: 16, height: 16)
            return img
        }
    }
    // Fall back to config dir
    let configIcon = (configDir as NSString).appendingPathComponent("icon.png")
    if let img = NSImage(contentsOfFile: configIcon) {
        img.isTemplate = true
        img.size = NSSize(width: 16, height: 16)
        return img
    }
    return nil
}

func loadChannelIcon(id: String, sfSymbol: String, label: String) -> NSImage? {
    let filename = "\(id).png"
    // Try bundle resources first
    if let resourcePath = Bundle.main.resourcePath {
        let bundlePath = (resourcePath as NSString).appendingPathComponent(filename)
        if let img = NSImage(contentsOfFile: bundlePath) {
            img.size = NSSize(width: 16, height: 16)
            return img
        }
    }
    // Fall back to config dir
    let customPath = (configDir as NSString).appendingPathComponent(filename)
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

// ── Settings UI ─────────────────────────────────────────────────────
func promptForCredential(title: String, key: String, secure: Bool = true) {
    let alert = NSAlert()
    alert.messageText = title
    alert.informativeText = "This will be stored in your macOS Keychain."
    alert.addButton(withTitle: "Save")
    alert.addButton(withTitle: "Cancel")

    let field: NSTextField
    if secure {
        field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
    } else {
        field = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
    }
    field.placeholderString = key

    // Pre-fill with existing value
    if let existing = KeychainHelper.read(key: key) {
        field.stringValue = existing
    }

    alert.accessoryView = field
    alert.window.initialFirstResponder = field

    let response = alert.runModal()
    if response == .alertFirstButtonReturn {
        let value = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if !value.isEmpty {
            KeychainHelper.save(key: key, value: value)
        }
    }
}

func missingCredentials(for channelID: String) -> [String] {
    var missing: [String] = []
    switch channelID {
    case "telegram":
        if KeychainHelper.read(key: "TELEGRAM_BOT_TOKEN") == nil { missing.append("TELEGRAM_BOT_TOKEN") }
        if KeychainHelper.read(key: "TELEGRAM_CHAT_ID") == nil { missing.append("TELEGRAM_CHAT_ID") }
    case "slack":
        if KeychainHelper.read(key: "SLACK_WEBHOOK_URL") == nil { missing.append("SLACK_WEBHOOK_URL") }
    default:
        break
    }
    return missing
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

        if let icon = loadIcon() {
            statusItem.button?.image = icon
        }

        statusItem.button?.target = self
        statusItem.button?.action = #selector(statusBarClicked)

        watchConfigFile()
    }

    // MARK: - Menu

    @objc func statusBarClicked() {
        let menu = buildMenu()
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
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

        let settingsItem = NSMenuItem(title: "Settings...", action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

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

        let missing = missingCredentials(for: id)
        if !missing.isEmpty {
            let alert = NSAlert()
            alert.messageText = "Missing credentials for \(id)"
            alert.informativeText = "The following are not configured: \(missing.joined(separator: ", "))"
            alert.addButton(withTitle: "Configure Now")
            alert.addButton(withTitle: "Switch Anyway")
            alert.addButton(withTitle: "Cancel")

            let response = alert.runModal()
            switch response {
            case .alertFirstButtonReturn:
                showSettingsForChannel(id)
                writeChannel(id)
            case .alertSecondButtonReturn:
                writeChannel(id)
            default:
                return
            }
        } else {
            writeChannel(id)
        }
    }

    @objc func openSettings() {
        NSApp.activate(ignoringOtherApps: true)
        promptForCredential(title: "Telegram Bot Token", key: "TELEGRAM_BOT_TOKEN")
        promptForCredential(title: "Telegram Chat ID", key: "TELEGRAM_CHAT_ID", secure: false)
        promptForCredential(title: "Slack Webhook URL", key: "SLACK_WEBHOOK_URL")
    }

    func showSettingsForChannel(_ channelID: String) {
        NSApp.activate(ignoringOtherApps: true)
        switch channelID {
        case "telegram":
            promptForCredential(title: "Telegram Bot Token", key: "TELEGRAM_BOT_TOKEN")
            promptForCredential(title: "Telegram Chat ID", key: "TELEGRAM_CHAT_ID", secure: false)
        case "slack":
            promptForCredential(title: "Slack Webhook URL", key: "SLACK_WEBHOOK_URL")
        default:
            break
        }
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
