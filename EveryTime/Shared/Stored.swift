import SwiftUI

/// Codable value persisted as JSON in UserDefaults, through `StoreCodec`.
@propertyWrapper
struct Stored<Value: Codable>: DynamicProperty {
    @AppStorage private var data: Data
    private let defaultValue: Value
    private let key: String
    private let store: UserDefaults?

    init(wrappedValue: Value, _ key: String, store: UserDefaults? = nil) {
        defaultValue = wrappedValue
        self.key = key
        self.store = store
        _data = AppStorage(wrappedValue: Data(), key, store: store)
    }

    var wrappedValue: Value {
        get { DecodedCache.value(Value.self, from: data, key: key) ?? defaultValue }
        nonmutating set {
            let defaults = store ?? AppData.defaults
            guard let new = StoreCodec.encode(newValue, replacing: defaults.data(forKey: key), key: key, in: defaults) else { return }
            data = new
        }
    }

    var projectedValue: Binding<Value> {
        Binding(get: { wrappedValue }, set: { wrappedValue = $0 })
    }
}

/// The last decoded value per key: views read a stored value many times per redraw.
enum DecodedCache {
    private static let lock = NSLock()
    private static var entries: [String: (data: Data, value: Any)] = [:]

    static func value<T: Decodable>(_ type: T.Type, from data: Data, key: String) -> T? {
        lock.lock()
        let entry = entries[key]
        lock.unlock()
        if let entry, entry.data == data, let value = entry.value as? T { return value }
        guard let value = StoreCodec.decode(type, from: data) else { return nil }
        lock.lock()
        entries[key] = (data, value)
        lock.unlock()
        return value
    }
}
