//
//  HeliumWindowController.swift
//  Helium
//
//  Created by Jaden Geller on 4/9/15.
//  Copyright (c) 2015 Jaden Geller. All rights reserved.
//

import AppKit
import WebKit

class HeliumWindowController: NSWindowController, NSWindowDelegate {
    convenience init() {
        self.init(window: nil)
    }
    
    // FIXME: Don't use IUO or var here
    var toolbar: BrowserToolbar!
    private override init(window: NSWindow?) {
        precondition(window == nil, "call init() with no window")
        let webController = WebViewController()
        webController.view.frame.size = .init(width: 480, height: 300)
        let window = HeliumWindow(contentViewController: webController)
        window.bind(.title, to: webController, withKeyPath: "title", options: nil)
                
        super.init(window: window)
        window.delegate = self
        
        // FIXME: Are there memeory leaks here?
        toolbar = BrowserToolbar(model: BrowserToolbar.Model(
            directionalNagivationButtonsModel: DirectionalNavigationButtonsToolbarItem.Model(
                observeCanGoBack: { handler in
                    webController.webView.observe(\.canGoBack, options: [.initial, .new]) { webView, change in
                        handler(webView.canGoBack)
                    }
                },
                observeCanGoForward: { handler in
                    webController.webView.observe(\.canGoForward, options: [.initial, .new]) { webView, change in
                        handler(webView.canGoForward)
                    }
                },
                backForwardList: webViewController.webView.backForwardList,
                navigateToBackForwardListItem: { backForwardListItem in webController.webView.go(to: backForwardListItem) }
            ),
            searchFieldModel: SearchFieldToolbarItem.Model(
                observeLocation: { handler in
                    webController.webView.observe(\.url, options: [.initial, .new]) { webView, change in
                        handler(webView.url)
                    }
                },
                navigateWithSearchTerm: { searchTerm in webController.loadAlmostURL(searchTerm) }
            ),
            zoomVideoToolbarButtonModel: ZoomVideoButtonToolbarItem.Model(
                zoomVideo: { [weak webController] in webController?.zoomVideo() }
            ),
            hideToolbarButtonModel: HideToolbarButtonToolbarItem.Model(
                hideToolbar: { [weak self] in self?.toolbarVisibility = .hidden }
            )
        ))
        
        window.titleVisibility = .hidden
        window.toolbar = toolbar
        
        NotificationCenter.default.addObserver(self, selector: #selector(HeliumWindowController.didBecomeActive), name: NSApplication.didBecomeActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(HeliumWindowController.willResignActive), name: NSApplication.willResignActiveNotification, object: nil)
                
        NotificationCenter.default.addObserver(self, selector: #selector(settingsDidChange),
                                               name: .heliumSettingsDidChange, object: nil)
        settingsDidChange()
    }
    
    var toolbarVisibility: ToolbarVisibility = UserSetting.toolbarVisibility {
        didSet {
            switch toolbarVisibility {
            case .visible:
                window!.styleMask.insert(.titled)
                window!.toolbar = toolbar
            case .hidden:
                window!.styleMask.remove(.titled)
                window!.toolbar = nil
            }
        }
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    private var webViewController: WebViewController {
        get {
            return self.window?.contentViewController as! WebViewController
        }
    }

    private var mouseOver: Bool = false
    
    var shouldBeTranslucentForMouseState: Bool {
        guard UserSetting.translucencyEnabled else { return false }
        
        switch UserSetting.translucencyMode {
        case .always:
            return true
        case .mouseOver:
            return mouseOver
        case .mouseOutside:
            return !mouseOver
        }
    }
    
    func updateTranslucency() {
        guard let window else { return }
        let translucent = shouldBeTranslucentForMouseState && UserSetting.opacityPercentage < 100
        let alpha: CGFloat = translucent ? CGFloat(min(100, max(10, UserSetting.opacityPercentage))) / 100 : 1
        window.ignoresMouseEvents = !NSApplication.shared.isActive && translucent
        // Avoid restarting compositor animations on repeated tracking/settings events.
        guard window.alphaValue != alpha || window.isOpaque != !translucent else { return }
        window.isOpaque = !translucent
        window.alphaValue = alpha
        InteractionLog.shared.record("window.compositing", [
            "window": String(window.windowNumber), "alpha": String(Double(alpha)),
            "opaque": String(window.isOpaque), "clickThrough": String(window.ignoresMouseEvents),
            "enabled": String(UserSetting.translucencyEnabled),
            "percentage": String(UserSetting.opacityPercentage), "mode": UserSetting.translucencyMode.rawValue
        ])
    }
    
    // MARK: Window lifecycle
    
    @objc private func settingsDidChange() {
        guard let window else { return }
        if UserSetting.disabledFullScreenFloat {
            window.collectionBehavior.remove(.canJoinAllSpaces)
            window.collectionBehavior.insert(.moveToActiveSpace)
        } else {
            window.collectionBehavior.remove(.moveToActiveSpace)
            window.collectionBehavior.insert(.canJoinAllSpaces)
        }
        toolbarVisibility = UserSetting.toolbarVisibility
        updateTranslucency()
    }

    // MARK: Mouse events
    override func mouseEntered(with event: NSEvent) {
        guard !mouseOver else { return }
        mouseOver = true
        updateTranslucency()
    }
    
    override func mouseExited(with event: NSEvent) {
        guard mouseOver else { return }
        mouseOver = false
        updateTranslucency()
    }
    
    // MARK: Translucency
        
    @objc func openLocationPress(_ sender: AnyObject) {
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = "Enter Destination URL"
        
        let urlField = NSTextField()
        urlField.frame = NSRect(x: 0, y: 0, width: 300, height: 20)
        urlField.lineBreakMode = .byTruncatingHead
        urlField.usesSingleLineMode = true
        
        alert.accessoryView = urlField
        alert.accessoryView!.becomeFirstResponder()
        alert.addButton(withTitle: "Load")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: self.window!, completionHandler: { response in
            if response == .alertFirstButtonReturn {
                // Load
                let text = (alert.accessoryView as! NSTextField).stringValue
                self.webViewController.loadAlmostURL(text)
            }
        })
        urlField.becomeFirstResponder()
    }
    
    @objc func openFilePress(_ sender: AnyObject) {
        let open = NSOpenPanel()
        open.allowsMultipleSelection = false
        open.canChooseFiles = true
        open.canChooseDirectories = false
        
        if open.runModal() == .OK {
            if let url = open.url {
                webViewController.loadURL(url)
            }
        }
    }

    @objc func setHomePage(_ sender: AnyObject){
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = "Enter new Home Page URL"
        
        let urlField = NSTextField()
        urlField.frame = NSRect(x: 0, y: 0, width: 300, height: 20)
        urlField.lineBreakMode = .byTruncatingHead
        urlField.usesSingleLineMode = true
        
        alert.accessoryView = urlField
        alert.addButton(withTitle: "Set")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: self.window!, completionHandler: { response in
            if response == .alertFirstButtonReturn {
                UserSetting.homePageURL = BrowserURL.parse(urlField.stringValue)?.absoluteString
            }
        })
    }
    
    //MARK: Actual functionality


    func validateURL(_ stringURL: String) -> Bool {
        BrowserURL.parse(stringURL) != nil
    }
    
    override func showWindow(_ sender: Any?) {
        super.showWindow(sender)
        
        // Focus search field
        if let searchFieldItem = window?.toolbar?.items.first(where: { item in
            item.itemIdentifier == .searchField
        }) as! SearchFieldToolbarItem? {
            searchFieldItem.beginSearchInteraction()
        }
    }
        
    @objc private func didBecomeActive() {
        window!.ignoresMouseEvents = false
    }
    
    @objc private func willResignActive() {
        guard let window = window else { return }
        window.ignoresMouseEvents = !window.isOpaque
    }
}
