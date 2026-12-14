import Cocoa
import Testing
@testable import Helium

struct BrowserURLTests {
    @Test(arguments: [
        (" example.com/path?q=hello#video ", "https://example.com/path?q=hello#video"),
        ("http://localhost:8080", "http://localhost:8080"),
        ("localhost:8080", "https://localhost:8080"),
        ("file:///tmp/movie.mp4", "file:///tmp/movie.mp4")
    ])
    func parsesAddresses(input: String, expected: String) {
        #expect(BrowserURL.parse(input)?.absoluteString == expected)
    }

    @Test(arguments: ["", "   ", "not a URL", "https://", "ftp://example.com", "https://user:password@example.com"])
    func rejectsInvalidAddresses(_ input: String) {
        #expect(BrowserURL.parse(input) == nil)
    }

    @Test(arguments: [
        ("helium://example.com/watch?v=123", "https://example.com/watch?v=123"),
        ("helium://https://example.com/watch?v=123", "https://example.com/watch?v=123"),
        ("helium://http://localhost:8080", "http://localhost:8080")
    ])
    func parsesSharedLinks(input: String, expected: String) {
        #expect(BrowserURL.sharedURL(input)?.absoluteString == expected)
    }

    @Test(arguments: ["h", "helium://", "https://example.com", "helium://file:///tmp/test.html"])
    func rejectsInvalidSharedLinks(_ input: String) {
        #expect(BrowserURL.sharedURL(input) == nil)
    }
}

struct UserDefaultTests {
    @Test func invalidStoredEnumUsesDefault() throws {
        let name = "HeliumTests." + UUID().uuidString
        let storage = try #require(UserDefaults(suiteName: name))
        defer { storage.removePersistentDomain(forName: name) }
        let setting = UserDefault(wrappedValue: ToolbarVisibility.visible, key: "toolbar", storage: storage)
        storage.set("unknown", forKey: "toolbar")
        #expect(setting.wrappedValue == .visible)
        storage.set(42, forKey: "toolbar")
        #expect(setting.wrappedValue == .visible)
        setting.wrappedValue = .hidden
        #expect(storage.string(forKey: "toolbar") == "hidden")
        #expect(setting.wrappedValue == .hidden)
    }

    @Test func optionalHomePageCanBeCleared() throws {
        let name = "HeliumTests." + UUID().uuidString
        let storage = try #require(UserDefaults(suiteName: name))
        defer { storage.removePersistentDomain(forName: name) }
        let setting = UserDefault(wrappedValue: Optional<String>.none, key: "home", storage: storage)
        #expect(setting.wrappedValue == nil)
        setting.wrappedValue = "https://example.com"
        #expect(storage.string(forKey: "home") == "https://example.com")
        #expect(setting.wrappedValue == "https://example.com")
        setting.wrappedValue = nil
        #expect(storage.object(forKey: "home") == nil)
        #expect(setting.wrappedValue == nil)
    }
}

@MainActor
struct WindowLifecycleTests {
    @Test func closedWindowIsRemovedFromManager() throws {
        let manager = WindowControllerManager()
        let controller = manager.newWindow()
        let window = try #require(controller.window)
        #expect(manager.managedControllers.count == 1)
        NotificationCenter.default.post(name: NSWindow.willCloseNotification, object: window)
        #expect(manager.managedControllers.isEmpty)
    }
}
