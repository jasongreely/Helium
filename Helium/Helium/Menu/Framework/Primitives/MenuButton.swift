//
//  MenuButton.swift
//  Helium
//
//  Created by Jaden Geller on 5/1/20.
//  Copyright © 2020 Jaden Geller. All rights reserved.
//

import Cocoa

struct MenuButton: PrimitiveMenu {
    var title: String
    var submenu: () -> Menu
    
    init(_ title: String, @MenuBuilder submenu: @escaping () -> Menu) {
        self.title = title
        self.submenu = submenu
    }

    func makeNSMenuItems() -> [NSMenuItem] {
        let menuItem = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let menu = HostingMenu(refreshesBeforeOpening: true, rootMenu: submenu)
        menuItem.submenu = menu
        menuItem.submenu!.title = title
        return [menuItem]
    }
}
