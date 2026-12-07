// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation
#if canImport(Security)
import Security
#endif

/// Where the app keeps its small secrets: the session tokens, the App Attest key id and the install id.
/// The keychain on Apple platforms (readable after the first unlock, this device only, never synced); memory where
/// there is no keychain (the SwiftPM build on Linux, where the core is tested).
protocol SecretStore: Sendable {
    func read(_ key: String) -> String?
    /// False when the value could not be kept; the caller decides what that means.
    @discardableResult func write(_ key: String, _ value: String) -> Bool
    func delete(_ key: String)
}

/// Memory only: tests, and platforms without a keychain.
final class MemorySecretStore: SecretStore, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: String] = [:]

    init() {}

    func read(_ key: String) -> String? {
        lock.lock(); defer { lock.unlock() }
        return values[key]
    }

    @discardableResult
    func write(_ key: String, _ value: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        values[key] = value
        return true
    }

    func delete(_ key: String) {
        lock.lock(); defer { lock.unlock() }
        values[key] = nil
    }
}

#if canImport(Security)
/// Generic passwords under one service name, one item per key.
struct KeychainSecretStore: SecretStore {
    let service: String

    init(service: String = "io.github.elija7580.publit.sherlane") {
        self.service = service
    }

    func read(_ key: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    func write(_ key: String, _ value: String) -> Bool {
        delete(key)
        let attributes: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecValueData as String: Data(value.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        return SecItemAdd(attributes as CFDictionary, nil) == errSecSuccess
    }

    func delete(_ key: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
        SecItemDelete(query as CFDictionary)
    }
}
#endif

enum SecretStores {
    /// The store the app uses: the keychain where there is one.
    static var standard: SecretStore {
        #if canImport(Security)
        return KeychainSecretStore()
        #else
        return MemorySecretStore()
        #endif
    }
}
