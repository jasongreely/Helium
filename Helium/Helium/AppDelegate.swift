//
//  AppDelegate.swift
//  Helium
//
//  Created by Jaden Geller on 4/9/15.
//  Copyright (c) 2015 Jaden Geller. All rights reserved.
//

import Cocoa

class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        resetWindowVisibility()
        NSAppleEventManager.shared().setEventHandler(
            self,
            andSelector: #selector(AppDelegate.handleURLEvent(_:withReply:)),
            forEventClass: AEEventClass(kInternetEventClass),
            andEventID: AEEventID(kAEGetURL)
        )
        UserDefaults.standard.set(false, forKey: "NSFullScreenMenuItemEverywhere")
    }
    
    func applicationWillTerminate(_ notification: Notification) {
        InteractionLog.shared.stop()
    }

    @objc func showInteractionLogs(_ sender: Any?) {
        NSWorkspace.shared.open(InteractionLog.shared.directory)
    }

    let windowControllerManager = WindowControllerManager()
    @objc func showNewWindow(_ sender: Any?) {
        resetWindowVisibility()
        InteractionLog.shared.record("window.new_requested")
        windowControllerManager.newWindow().showWindow(self)
    }
    
    //MARK: - handleURLEvent
    // Called when the App opened via URL.
    @objc func handleURLEvent(_ event: NSAppleEventDescriptor, withReply reply: NSAppleEventDescriptor) {
        
        guard let keyDirectObject = event.paramDescriptor(forKeyword: AEKeyword(keyDirectObject)),
            let urlString = keyDirectObject.stringValue,
            let urlObject = BrowserURL.sharedURL(urlString) else {
            
                return InteractionLog.shared.record("url.invalid_external_request")
                
        }
        
        resetWindowVisibility()
        let controller = windowControllerManager.newWindow()
        controller.showWindow(self)
        (controller.window?.contentViewController as? WebViewController)?.loadURL(urlObject)
        
    }
    
    func applicationOpenUntitledFile(_ sender: NSApplication) -> Bool {
        resetWindowVisibility()
        InteractionLog.shared.record("application.open_untitled")
        showExistingOrNewWindow()
        return true
    }
    
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        resetWindowVisibility()
        InteractionLog.shared.record("application.reopen", ["hasVisibleWindows": String(flag)])
        if !flag { showExistingOrNewWindow() }
        // We handled reopening; AppKit must not also request an untitled window.
        return false
    }
    private func resetWindowVisibility() {
        if UserSetting.translucencyEnabled { UserSetting.translucencyEnabled = false }
        if UserSetting.opacityPercentage != 100 { UserSetting.opacityPercentage = 100 }
        InteractionLog.shared.record("window.visibility_reset", ["percentage": "100"])
    }

    private func showExistingOrNewWindow() {
        if let controller = windowControllerManager.managedControllers.first {
            if controller.window?.isMiniaturized == true {
                controller.window?.deminiaturize(self)
            }
            controller.showWindow(self)
        } else {
            showNewWindow(self)
        }
    }
}

