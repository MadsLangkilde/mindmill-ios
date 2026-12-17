import Foundation
import MindWheelCore
import Security

/// The paired Macs and their device tokens live in the Keychain, readable only on this device after first unlock.
final class KeychainStore: SecretStore {
    private let service = "dk.langkilde.mindwheel"

    func read(_ name: String) -> Data? {
        var q = base(name)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess else { return nil }
        return out as? Data
    }

    func write(_ name: String, _ data: Data?) {
        SecItemDelete(base(name) as CFDictionary)
        guard let data else { return }
        var q = base(name)
        q[kSecValueData as String] = data
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(q as CFDictionary, nil)
    }

    private func base(_ name: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: name]
    }
}

final class DefaultsStore: PlainStore {
    private let defaults = UserDefaults.standard
    func string(_ name: String) -> String? { defaults.string(forKey: "mindwheel.\(name)") }
    func set(_ name: String, _ value: String?) { defaults.set(value, forKey: "mindwheel.\(name)") }
}

/// The response cache's copy on disk: one file in Caches, written off the main thread.
final class FileCacheDisk: CacheDisk {
    private let url: URL
    private let queue = DispatchQueue(label: "mindwheel.cache", qos: .utility)

    init() {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        url = dir.appendingPathComponent("mindwheel-responses.json")
    }

    func load() -> Data? { try? Data(contentsOf: url) }

    func save(_ data: Data) {
        let url = url
        queue.async { try? data.write(to: url, options: .atomic) }
    }
}
