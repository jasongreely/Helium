import Foundation

extension Notification.Name {
    static let heliumSettingsDidChange = Notification.Name("HeliumSettingsDidChange")
}

/// Persists the original preference formats without adding conformances to standard types.
@propertyWrapper
struct UserDefault<Value> {
    let key: String
    let defaultValue: Value
    let storage: UserDefaults
    private let decode: (Any) -> Value?
    private let encode: (Value) -> Any?

    private init(wrappedValue: Value, key: String, storage: UserDefaults,
                 decode: @escaping (Any) -> Value?, encode: @escaping (Value) -> Any?) {
        self.key = key
        self.defaultValue = wrappedValue
        self.storage = storage
        self.decode = decode
        self.encode = encode
    }

    init(wrappedValue: Value, key: String, storage: UserDefaults = .standard) where Value: RawRepresentable {
        self.init(wrappedValue: wrappedValue, key: key, storage: storage,
                  decode: { ($0 as? Value.RawValue).flatMap(Value.init(rawValue:)) },
                  encode: { $0.rawValue })
    }

    init(wrappedValue: Bool, key: String, storage: UserDefaults = .standard) where Value == Bool {
        self.init(wrappedValue: wrappedValue, key: key, storage: storage,
                  decode: { $0 as? Bool }, encode: { $0 })
    }

    init(wrappedValue: Int, key: String, storage: UserDefaults = .standard) where Value == Int {
        self.init(wrappedValue: wrappedValue, key: key, storage: storage,
                  decode: { $0 as? Int }, encode: { $0 })
    }

    init(wrappedValue: String?, key: String, storage: UserDefaults = .standard) where Value == String? {
        self.init(wrappedValue: wrappedValue, key: key, storage: storage,
                  decode: { ($0 as? String).map { Optional.some($0) } },
                  encode: { $0 })
    }

    var wrappedValue: Value {
        get {
            guard let stored = storage.object(forKey: key), let value = decode(stored) else {
                return defaultValue
            }
            return value
        }
        nonmutating set {
            if let value = encode(newValue) {
                storage.set(value, forKey: key)
            } else {
                storage.removeObject(forKey: key)
            }
            NotificationCenter.default.post(name: .heliumSettingsDidChange, object: storage)
        }
    }
}
