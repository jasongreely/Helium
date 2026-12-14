import Cocoa

class WindowControllerManager: NSObject {
    private(set) var managedControllers: [HeliumWindowController] = []

    override init() {
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(windowWillClose(_:)),
                                               name: NSWindow.willCloseNotification, object: nil)
    }

    func newWindow() -> HeliumWindowController {
        InteractionLog.shared.record("window.create_begin", ["managedCount": String(managedControllers.count)])
        let controller = HeliumWindowController()
        managedControllers.append(controller)
        InteractionLog.shared.record("window.created", [
            "window": String(controller.window?.windowNumber ?? -1),
            "managedCount": String(managedControllers.count)
        ])
        return controller
    }

    @objc private func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        let closingControllers = managedControllers.filter { $0.window === window }
        guard !closingControllers.isEmpty else { return }
        managedControllers.removeAll { $0.window === window }
        InteractionLog.shared.record("window.removed", [
            "window": String(window.windowNumber), "managedCount": String(managedControllers.count)
        ])
        // Keep the controller alive until AppKit finishes delivering close notifications.
        DispatchQueue.main.async {
            withExtendedLifetime(closingControllers) {}
        }
    }
}
