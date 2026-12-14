//
//  HelpMenu.swift
//  Helium
//
//  Created by Jaden Geller on 5/14/20.
//  Copyright © 2020 Jaden Geller. All rights reserved.
//

import Cocoa

struct HelpMenu: Menu {
    var body: Menu {
        List {
            Button("\(Bundle.main.name) Help", action: #selector(NSApplication.showHelp(_:)))
            Button("Show Interaction Logs", action: #selector(AppDelegate.showInteractionLogs(_:)))
        }
    }
}
