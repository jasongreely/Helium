import WebKit

/// Adapts page fullscreen requests to the existing floating window, including nested frames.
enum WindowedFullscreen {
    static func configure(_ configuration: WKWebViewConfiguration) {
        configuration.userContentController.addUserScript(WKUserScript(
            source: script, injectionTime: .atDocumentStart, forMainFrameOnly: false
        ))
        configuration.userContentController.add(FullscreenLogHandler(), name: "heliumFullscreen")
    }

    private final class FullscreenLogHandler: NSObject, WKScriptMessageHandler {
        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let event = message.body as? String,
                  ["enter", "exit", "no_player", "unsupported_property"].contains(event) else { return }
            InteractionLog.shared.record("video.window_fullscreen", [
                "event": event, "mainFrame": String(message.frameInfo.isMainFrame),
                "origin": InteractionLog.origin(message.frameInfo.request.url)
            ])
        }
    }

    static let script = #"""
(() => {
    if (window.__heliumFullscreen) return;
    let active = null;
    let saved = [];
    let scrollPosition = null;
    const channel = 'helium-window-fullscreen-v1';

    function report(event) {
        window.webkit?.messageHandlers.heliumFullscreen?.postMessage(event);
    }
    function setStyle(element, properties) {
        for (const [name, value] of Object.entries(properties)) {
            saved.push([element, name, element.style.getPropertyValue(name),
                        element.style.getPropertyPriority(name)]);
            element.style.setProperty(name, value, 'important');
        }
    }
    function changed(element) {
        element.dispatchEvent(new Event('fullscreenchange', { bubbles: true }));
        element.dispatchEvent(new Event('webkitfullscreenchange', { bubbles: true }));
        window.dispatchEvent(new Event('resize'));
    }
    function notifyParent(entering) {
        if (window !== window.parent) {
            window.parent.postMessage({ channel, action: entering ? 'enter' : 'exit' }, '*');
        }
    }
    function restore() {
        for (const [element, name, value, priority] of saved.reverse()) {
            if (value) element.style.setProperty(name, value, priority);
            else element.style.removeProperty(name);
        }
        saved = [];
    }
    function exit() {
        if (!active) return Promise.resolve();
        const old = active;
        active = null;
        if (old.tagName === 'IFRAME') {
            old.contentWindow?.postMessage({ channel, action: 'exitChild' }, '*');
        }
        restore();
        if (scrollPosition) window.scrollTo(...scrollPosition);
        scrollPosition = null;
        changed(old);
        notifyParent(false);
        report('exit');
        return Promise.resolve();
    }
    function enter(element) {
        if (!element?.isConnected) return Promise.reject(new TypeError('Detached fullscreen element'));
        if (active === element) return Promise.resolve();
        if (active) exit();
        active = element;
        scrollPosition = [window.scrollX, window.scrollY];
        // Keep the player in its original DOM so controls, playback and event handlers survive.
        // Remove clipping/containing blocks on ancestors of nested players.
        for (let parent = element.parentElement; parent; parent = parent.parentElement) {
            setStyle(parent, {
                transform: 'none', filter: 'none', perspective: 'none', contain: 'none',
                'will-change': 'auto', overflow: 'visible', 'clip-path': 'none',
                opacity: '1', isolation: 'auto', 'z-index': 'auto'
            });
        }
        setStyle(document.documentElement, { overflow: 'hidden' });
        setStyle(element, {
            position: 'fixed', inset: '0', width: '100vw', height: '100vh',
            'min-width': '0', 'min-height': '0', 'max-width': 'none', 'max-height': 'none',
            margin: '0', padding: '0', border: '0', 'box-sizing': 'border-box',
            'z-index': '2147483647', background: 'black', visibility: 'visible',
            transform: 'none', 'object-fit': 'contain'
        });
        // Size the video without hiding sibling player controls or captions.
        if (element.tagName !== 'VIDEO' && element.tagName !== 'IFRAME') {
            for (const video of element.querySelectorAll('video')) {
                setStyle(video, { width: '100%', height: '100%', 'max-width': 'none',
                                  'max-height': 'none', 'object-fit': 'contain' });
            }
        }
        changed(element);
        notifyParent(true);
        report('enter');
        return Promise.resolve();
    }
    function define(object, name, descriptor) {
        try { Object.defineProperty(object, name, { configurable: true, ...descriptor }); }
        catch (_) { report('unsupported_property'); }
    }
    // Players use these APIs to enter/exit fullscreen and update their controls.
    for (const name of ['requestFullscreen', 'webkitRequestFullscreen', 'webkitRequestFullScreen']) {
        define(Element.prototype, name, { value: function() { return enter(this); } });
    }
    for (const name of ['exitFullscreen', 'webkitExitFullscreen', 'webkitCancelFullScreen']) {
        define(Document.prototype, name, { value: exit });
    }
    for (const name of ['fullscreenEnabled', 'webkitFullscreenEnabled']) {
        define(Document.prototype, name, { get: () => true });
    }
    for (const name of ['fullscreenElement', 'webkitFullscreenElement', 'webkitCurrentFullScreenElement']) {
        define(Document.prototype, name, { get: () => active });
    }
    define(Document.prototype, 'webkitIsFullScreen', { get: () => active !== null });
    for (const name of ['webkitEnterFullscreen', 'webkitEnterFullScreen']) {
        define(HTMLVideoElement.prototype, name, { value: function() { return enter(this); } });
    }
    for (const name of ['webkitExitFullscreen', 'webkitExitFullScreen']) {
        define(HTMLVideoElement.prototype, name, { value: exit });
    }
    // Each frame runs this script. Match messages to actual child windows, never URLs.
    window.addEventListener('message', event => {
        if (event.data?.channel !== channel) return;
        if (event.source === window.parent && event.data.action === 'exitChild') {
            exit();
            return;
        }
        const frame = Array.from(document.querySelectorAll('iframe'))
            .find(frame => frame.contentWindow === event.source);
        if (!frame) return;
        if (event.data.action === 'enter') enter(frame);
        if (event.data.action === 'exit' && active === frame) exit();
    });
    document.addEventListener('keydown', event => {
        if (event.key === 'Escape' && active) {
            event.preventDefault();
            event.stopImmediatePropagation();
            exit();
        }
    }, true);
    window.addEventListener('pagehide', () => { if (active) exit(); });
    window.__heliumFullscreen = {
        exit,
        toggle() {
            if (active) { exit(); return 'exited'; }
            const candidates = Array.from(document.querySelectorAll('video, iframe'))
                .map(element => ({ element, rect: element.getBoundingClientRect() }))
                .filter(({ rect }) => rect.width > 0 && rect.height > 0 &&
                    rect.bottom > 0 && rect.right > 0 && rect.top < innerHeight && rect.left < innerWidth)
                .sort((a, b) => b.rect.width * b.rect.height - a.rect.width * a.rect.height);
            if (!candidates.length) { report('no_player'); return 'no_player'; }
            enter(candidates[0].element);
            return 'entered';
        }
    };
})();
"""#
}
