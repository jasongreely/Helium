import Cocoa

/// All mutable writer/watchdog state is confined to queue. AppKit objects never cross it.
final class InteractionLog: @unchecked Sendable {
    static let shared = InteractionLog()
    let directory: URL
    private let queue = DispatchQueue(label: "com.helium.interaction-log", qos: .utility)
    private let session = UUID().uuidString
    private let formatter = ISO8601DateFormatter()
    private var handle: FileHandle?
    private var bytes = 0
    private var timer: DispatchSourceTimer?
    private var pendingSince: TimeInterval?
    private var reportedStall = false
    private var observers: [NSObjectProtocol] = []

    var fileURL: URL { directory.appendingPathComponent("interactions.jsonl") }
    private var markerURL: URL { directory.appendingPathComponent("running-session") }

    init(directory: URL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/Helium", isDirectory: true)) {
        self.directory = directory
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    }

    /// Call once on the main thread, before creating windows.
    func start() {
        queue.sync {
            do {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                        attributes: [.posixPermissions: 0o700])
                try openFile()
                if let previous = try? String(contentsOf: markerURL, encoding: .utf8) {
                    write("session.previous_unclean_exit", ["previousSession": previous])
                }
                try session.write(to: markerURL, atomically: true, encoding: .utf8)
                write("session.start", [
                    "pid": String(ProcessInfo.processInfo.processIdentifier),
                    "version": Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "",
                    "os": ProcessInfo.processInfo.operatingSystemVersionString
                ])
            } catch {
                NSLog("Interaction log setup failed: %@", String(describing: error))
            }
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now() + 1, repeating: 1)
            timer.setEventHandler { [weak self] in self?.checkMainThread() }
            self.timer = timer
            timer.resume()
        }
        let names: [Notification.Name] = [
            NSWindow.didBecomeKeyNotification, NSWindow.willCloseNotification,
            NSWindow.didEndLiveResizeNotification, NSWindow.didMiniaturizeNotification,
            NSWindow.didDeminiaturizeNotification, NSApplication.didBecomeActiveNotification,
            NSApplication.didResignActiveNotification
        ]
        for name in names {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                var fields: [String: String] = [:]
                if let window = note.object as? NSWindow {
                    fields["window"] = String(window.windowNumber)
                }
                self?.record(note.name.rawValue, fields)
            })
        }
        NSLog("Interaction log: %@", fileURL.path)
    }

    func record(_ event: String, _ fields: [String: String] = [:]) {
        let timestamp = Date()
        queue.async { self.write(event, fields, at: timestamp) }
    }

    func stop() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers.removeAll()
        queue.sync {
            timer?.cancel()
            timer = nil
            write("session.end")
            do {
                try handle?.synchronize()
                try handle?.close()
                handle = nil
                try FileManager.default.removeItem(at: markerURL)
            } catch {
                NSLog("Interaction log shutdown failed: %@", String(describing: error))
            }
        }
    }

    /// Only origins are recorded: no credentials, paths, query strings, or fragments.
    static func origin(_ url: URL?) -> String {
        guard let url = url else { return "none" }
        if url.isFileURL { return "file://[redacted]" }
        guard let scheme = url.scheme, let host = url.host else { return "[redacted]" }
        return "\(scheme)://\(host)"
    }

    private func openFile() throws {
        if !FileManager.default.fileExists(atPath: fileURL.path) {
            guard FileManager.default.createFile(atPath: fileURL.path, contents: nil,
                                                attributes: [.posixPermissions: 0o600]) else {
                throw CocoaError(.fileWriteUnknown)
            }
        }
        handle = try FileHandle(forWritingTo: fileURL)
        bytes = Int(try handle?.seekToEnd() ?? 0)
    }

    private func write(_ event: String, _ fields: [String: String] = [:], at date: Date = Date()) {
        guard handle != nil else { return }
        do {
            // Keep at most four files, each approximately 5 MiB.
            if bytes >= 5 * 1024 * 1024 {
                try handle?.close()
                handle = nil
                let manager = FileManager.default
                for index in stride(from: 3, through: 1, by: -1) {
                    let destination = directory.appendingPathComponent("interactions.\(index).jsonl")
                    let source = index == 1 ? fileURL :
                        directory.appendingPathComponent("interactions.\(index - 1).jsonl")
                    if manager.fileExists(atPath: destination.path) { try manager.removeItem(at: destination) }
                    if manager.fileExists(atPath: source.path) { try manager.moveItem(at: source, to: destination) }
                }
                try openFile()
            }
            let row: [String: Any] = [
                "time": formatter.string(from: date), "session": session,
                "event": event, "fields": fields
            ]
            var data = try JSONSerialization.data(withJSONObject: row, options: [.sortedKeys])
            data.append(0x0A)
            try handle?.write(contentsOf: data)
            bytes += data.count
        } catch {
            NSLog("Interaction log write failed: %@", String(describing: error))
            try? handle?.close()
            handle = nil
        }
    }

    private func checkMainThread() {
        let now = ProcessInfo.processInfo.systemUptime
        if let since = pendingSince {
            if now - since >= 3 && !reportedStall {
                reportedStall = true
                write("main_thread.stall", ["seconds": String(now - since)])
            }
            return
        }
        pendingSince = now
        // Only one outstanding probe, even during an indefinite hang.
        DispatchQueue.main.async {
            self.queue.async {
                if self.reportedStall, let since = self.pendingSince {
                    self.write("main_thread.recovered", [
                        "seconds": String(ProcessInfo.processInfo.systemUptime - since)
                    ])
                }
                self.pendingSince = nil
                self.reportedStall = false
            }
        }
    }
}

/// Records dispatch boundaries so an action that never returns is visible in the stream.
final class HeliumApplication: NSApplication {
    override func sendAction(_ action: Selector, to target: Any?, from sender: Any?) -> Bool {
        // Pressure/gesture recognizers send empty actions at input-event frequency.
        // Preserve dispatch without allocating and writing two log records per callback.
        guard !NSStringFromSelector(action).isEmpty else {
            return super.sendAction(action, to: target, from: sender)
        }
        let id = UUID().uuidString
        var fields = ["id": id, "selector": NSStringFromSelector(action)]
        if let menu = sender as? NSMenuItem {
            // History titles can contain browsing data; use menu position instead.
            fields["menuIndex"] = String(menu.menu?.index(of: menu) ?? -1)
            fields["menu"] = menu.menu?.title ?? ""
        }
        if let sender = sender {
            fields["sender"] = String(describing: type(of: sender))
        }
        InteractionLog.shared.record("action.begin", fields)
        let handled = super.sendAction(action, to: target, from: sender)
        InteractionLog.shared.record("action.end", ["id": id, "handled": String(handled)])
        return handled
    }

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown, .leftMouseUp, .rightMouseUp:
            InteractionLog.shared.record("input.mouse", [
                "type": String(event.type.rawValue), "window": String(event.windowNumber),
                "x": String(Int(event.locationInWindow.x)), "y": String(Int(event.locationInWindow.y))
            ])
        default:
            break
        }
        super.sendEvent(event)
    }
}
