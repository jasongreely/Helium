import Cocoa

class HostingMenu: NSMenu, NSMenuDelegate {
    private let rootMenu: () -> Menu
    private let refreshesBeforeOpening: Bool

    init(refreshesBeforeOpening: Bool = false, rootMenu: @escaping () -> Menu) {
        self.rootMenu = rootMenu
        self.refreshesBeforeOpening = refreshesBeforeOpening
        super.init(title: "")
        items = rootMenu().makeNSMenuItems()
        delegate = self
    }

    // Leave NSMenu.update() to AppKit for validation. Replacing the menu bar there
    // invalidates the very menu item AppKit is trying to track.
    func menuNeedsUpdate(_ menu: NSMenu) {
        guard refreshesBeforeOpening else { return }
        items = rootMenu().makeNSMenuItems()
    }

    func menuWillOpen(_ menu: NSMenu) {
        InteractionLog.shared.record("menu.open", ["menu": title])
    }

    func menuDidClose(_ menu: NSMenu) {
        InteractionLog.shared.record("menu.close", ["menu": title])
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
