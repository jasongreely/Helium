//
//  ViewController.swift
//  Helium
//
//  Created by Jaden Geller on 4/9/15.
//  Copyright (c) 2015 Jaden Geller. All rights reserved.
//

import Cocoa
import WebKit

class HeliumWebView: WKWebView {
    override var mouseDownCanMoveWindow: Bool {
        true
    }
}

class WebViewController: NSViewController, WKNavigationDelegate {
    
    private let diagnosticID = UUID().uuidString
    private var loadGeneration = 0

    private func logPageLoadState(_ event: String) {
        let generation = loadGeneration
        var fields = [
            "webView": diagnosticID,
            "origin": InteractionLog.origin(webView.url),
            "loading": String(webView.isLoading),
            "progress": String(webView.estimatedProgress),
            "generation": String(generation)
        ]
        InteractionLog.shared.record(event, fields)
        // One bounded snapshot per slow load, plus completion. No DOM text or resource URLs.
        webView.evaluateJavaScript("""
            (() => {
                const timing = performance.getEntriesByType('navigation')[0];
                const images = Array.from(document.images);
                return {
                    readyState: document.readyState,
                    imageCount: String(images.length),
                    pendingImages: String(images.filter(i => !i.complete).length),
                    brokenImages: String(images.filter(i => i.complete && i.currentSrc && i.naturalWidth === 0).length),
                    resourceCount: String(performance.getEntriesByType('resource').length),
                    responseMS: String(Math.round(timing?.responseStart ?? 0)),
                    domReadyMS: String(Math.round(timing?.domContentLoadedEventEnd ?? 0)),
                    loadMS: String(Math.round(timing?.loadEventEnd ?? 0)),
                    videoCount: String(document.querySelectorAll('video').length)
                };
            })()
            """) { [weak self] result, _ in
                guard let self, self.loadGeneration == generation,
                      let snapshot = result as? [String: String] else { return }
                fields.merge(snapshot) { _, new in new }
                InteractionLog.shared.record("page.snapshot", fields)
            }
    }

    private func logNavigation(_ event: String, url: URL? = nil, error: Error? = nil) {
        var fields = ["webView": diagnosticID, "origin": InteractionLog.origin(url ?? webView.url)]
        if let error = error as NSError? {
            fields["errorDomain"] = error.domain
            fields["errorCode"] = String(error.code)
        }
        InteractionLog.shared.record(event, fields)
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        loadGeneration += 1
        let generation = loadGeneration
        logNavigation("navigation.start")
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in
            guard let self, self.loadGeneration == generation, self.webView.isLoading else { return }
            self.logPageLoadState("navigation.slow")
        }
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        logNavigation("navigation.commit")
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        logNavigation("navigation.finish")
        logBrowserCapabilities()
        logPageLoadState("navigation.completed_state")
    }

    private func logBrowserCapabilities() {
        let origin = InteractionLog.origin(webView.url)
        webView.evaluateJavaScript("""
            (() => {
                const video = document.createElement('video');
                return {
                    userAgent: navigator.userAgent,
                    mediaSource: String(typeof MediaSource !== 'undefined'),
                    encryptedMedia: String(typeof navigator.requestMediaKeySystemAccess === 'function'),
                    h264: video.canPlayType('video/mp4; codecs="avc1.42E01E"'),
                    hls: video.canPlayType('application/vnd.apple.mpegurl'),
                    viewportWidth: String(window.innerWidth)
                };
            })()
            """) { [weak self] result, error in
                guard let self else { return }
                if var fields = result as? [String: String] {
                    fields["webView"] = self.diagnosticID
                    fields["origin"] = origin
                    InteractionLog.shared.record("browser.capabilities", fields)
                } else {
                    self.logNavigation("browser.capabilities_failed", error: error)
                }
            }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        logNavigation("navigation.provisional_failure", error: error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        logNavigation("navigation.failure", error: error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        logNavigation("web_content.process_terminated")
    }

    
    override func loadView() {
        let container = NSView()
        // Keep WebKit's composited scrolling layers in a layer-backed hierarchy.
        container.wantsLayer = true
        container.addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        ))
        self.view = container
    }
    
    // MARK: View lifecycle
    override func viewDidLoad() {
        super.viewDidLoad()
        
        
        bind(.title, to: webView, withKeyPath: "title", options: nil)
        
        // Layout webview
        view.addSubview(webView)
        webView.frame = view.bounds
        webView.autoresizingMask = [.width, .height]
        
        
        // Setup magic URLs
        webView.navigationDelegate = self
        
        // Allow zooming
        webView.allowsMagnification = true
        
        // Enable inspector
        #if DEBUG
        if #available(macOS 13.3, *) {
            webView.isInspectable = true
        }
        #endif

        // Alow back and forth
        webView.allowsBackForwardNavigationGestures = true
                
        if let homePage = UserSetting.homePageURL {
            loadAlmostURL(homePage)
        }
    }
    
    func zoomVideo() {
        webView.evaluateJavaScript("window.__heliumFullscreen?.toggle()") { [weak self] result, error in
            self?.logNavigation(error == nil ? "video.expand_command" : "video.expand_failed", error: error)
        }
    }

    @objc func resetZoomLevel(_ sender: AnyObject) {
        webView.magnification = 1
    }
    @objc func zoomIn(_ sender: AnyObject) {
        webView.magnification += 0.1
    }
    @objc func zoomOut(_ sender: AnyObject) {
        webView.magnification -= 0.1
    }
    
    func loadAlmostURL(_ text: String) {
        if let url = BrowserURL.parse(text) {
            loadURL(url)
        }
    }

    // MARK: Loading
    
    func loadURL(_ url: URL) {
        logNavigation("navigation.request", url: url)
        if url.isFileURL {
            webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        } else {
            webView.load(URLRequest(url: url))
        }
    }
    
    let webView: HeliumWebView = {
        let configuration = WKWebViewConfiguration()
        WindowedFullscreen.configure(configuration)
        // Preserve WebKit's platform identity and append Safari compatibility tokens.
        // Google otherwise serves its legacy interface to the bare embedded-WebKit UA.
        // Use the installed Safari version instead of permanently claiming an old release.
        if let safari = Bundle(url: URL(fileURLWithPath: "/Applications/Safari.app")),
           let version = safari.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
            // 605.1.15 is Safari's frozen compatibility token, not the engine version.
            configuration.applicationNameForUserAgent = "Version/\(version) Safari/605.1.15"
        }
        return HeliumWebView(frame: .zero, configuration: configuration)
    }()
    
    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        if navigationResponse.isForMainFrame, let response = navigationResponse.response as? HTTPURLResponse {
            InteractionLog.shared.record("navigation.response", [
                "webView": diagnosticID, "origin": InteractionLog.origin(response.url),
                "status": String(response.statusCode), "mimeType": response.mimeType ?? "unknown"
            ])
        }
        decisionHandler(.allow)
    }

    // Observe top-level navigation without logging every advertising iframe.
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: (WKNavigationActionPolicy) -> Void) {
        
        if navigationAction.targetFrame?.isMainFrame != false {
            logNavigation("navigation.allowed", url: navigationAction.request.url)
        }
        decisionHandler(WKNavigationActionPolicy.allow)
    }

}

