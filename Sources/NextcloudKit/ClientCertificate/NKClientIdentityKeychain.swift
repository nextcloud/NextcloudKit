// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

#if os(iOS) || os(visionOS)

import Foundation
import Security

///
/// The keychain operations ``NKClientIdentityStore`` relies on, so its logic can be tested without keychain entitlements.
///
protocol NKClientIdentityKeychain: Sendable {
    ///
    /// Stores the identity under the label. Succeeds when its certificate or key is stored already, e.g. for a renewed certificate.
    ///
    func addIdentity(_ identity: SecIdentity, label: String) throws(NKClientIdentityError)

    func identity(label: String) throws(NKClientIdentityError) -> SecIdentity?

    ///
    /// Deletes the certificate, and its private key unless another stored certificate shares it.
    ///
    func deleteIdentity(label: String) throws(NKClientIdentityError)

    /// The labels of all stored identities that start with the prefix.
    func identityLabels(prefix: String) throws(NKClientIdentityError) -> [String]

    func data(service: String, account: String) throws(NKClientIdentityError) -> Data?

    func setData(_ data: Data, service: String, account: String) throws(NKClientIdentityError)

    /// Deletes the item, or all of the service's items when `account` is `nil`.
    func deleteData(service: String, account: String?) throws(NKClientIdentityError)
}

///
/// The keychain, with items readable after the first unlock on this device only.
///
struct NKSystemClientIdentityKeychain: NKClientIdentityKeychain {
    /// When `nil`, new items go to the entitlements' first group and queries search all of the app's groups.
    let accessGroup: String?

    private func query(_ itemClass: CFString, _ attributes: [CFString: Any] = [:]) -> [CFString: Any] {
        var query = attributes
        query[kSecClass] = itemClass
        query[kSecAttrAccessGroup] = accessGroup

        return query
    }

    // MARK: - Identities

    func addIdentity(_ identity: SecIdentity, label: String) throws(NKClientIdentityError) {
        var certificate: SecCertificate?
        SecIdentityCopyCertificate(identity, &certificate)

        guard let certificate else { throw .noIdentity }

        var add: [CFString: Any] = [
            kSecValueRef: identity,
            kSecAttrLabel: label,
            kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        add[kSecAttrAccessGroup] = accessGroup

        var status = SecItemAdd(add as CFDictionary, nil)

        // The key is stored already, e.g. for a renewed certificate, so add the certificate alone.
        if status == errSecDuplicateItem {
            var addCertificate = add
            addCertificate[kSecValueRef] = certificate
            addCertificate[kSecClass] = kSecClassCertificate
            status = SecItemAdd(addCertificate as CFDictionary, nil)
        }

        // The certificate is stored already, possibly under another label.
        if status == errSecDuplicateItem {
            status = SecItemUpdate(query(kSecClassCertificate, [kSecValueRef: certificate]) as CFDictionary, [kSecAttrLabel: label] as CFDictionary)
        }

        guard status == errSecSuccess else { throw NKClientIdentityError(keychainStatus: status) }
    }

    func identity(label: String) throws(NKClientIdentityError) -> SecIdentity? {
        let query = query(kSecClassIdentity, [kSecAttrLabel: label, kSecReturnRef: true, kSecMatchLimit: kSecMatchLimitOne])
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)

        switch status {
        case errSecSuccess:
            // swiftlint:disable:next force_cast
            return result.map { $0 as! SecIdentity }
        case errSecItemNotFound:
            return nil
        default:
            throw NKClientIdentityError(keychainStatus: status)
        }
    }

    func deleteIdentity(label: String) throws(NKClientIdentityError) {
        let certificate = query(kSecClassCertificate, [kSecAttrLabel: label, kSecReturnAttributes: true, kSecMatchLimit: kSecMatchLimitOne])
        var result: CFTypeRef?
        let status = SecItemCopyMatching(certificate as CFDictionary, &result)

        if status == errSecItemNotFound {
            return
        }

        guard status == errSecSuccess else { throw NKClientIdentityError(keychainStatus: status) }

        let publicKeyHash = (result as? [CFString: Any])?[kSecAttrPublicKeyHash] as? Data
        let deleteStatus = SecItemDelete(query(kSecClassCertificate, [kSecAttrLabel: label]) as CFDictionary)

        guard deleteStatus == errSecSuccess || deleteStatus == errSecItemNotFound else { throw NKClientIdentityError(keychainStatus: deleteStatus) }

        guard let publicKeyHash, try certificateCount(publicKeyHash: publicKeyHash) == 0 else { return }

        let keyStatus = SecItemDelete(query(kSecClassKey, [kSecAttrApplicationLabel: publicKeyHash]) as CFDictionary)

        guard keyStatus == errSecSuccess || keyStatus == errSecItemNotFound else { throw NKClientIdentityError(keychainStatus: keyStatus) }
    }

    private func certificateCount(publicKeyHash: Data) throws(NKClientIdentityError) -> Int {
        let query = query(kSecClassCertificate, [kSecAttrPublicKeyHash: publicKeyHash, kSecReturnAttributes: true, kSecMatchLimit: kSecMatchLimitAll])
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)

        switch status {
        case errSecSuccess:
            return (result as? [Any])?.count ?? 1
        case errSecItemNotFound:
            return 0
        default:
            throw NKClientIdentityError(keychainStatus: status)
        }
    }

    func identityLabels(prefix: String) throws(NKClientIdentityError) -> [String] {
        let query = query(kSecClassCertificate, [kSecReturnAttributes: true, kSecMatchLimit: kSecMatchLimitAll])
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)

        switch status {
        case errSecSuccess:
            let items = result as? [[CFString: Any]] ?? []

            return items.compactMap { $0[kSecAttrLabel] as? String }.filter { $0.hasPrefix(prefix) }
        case errSecItemNotFound:
            return []
        default:
            throw NKClientIdentityError(keychainStatus: status)
        }
    }

    // MARK: - Data

    func data(service: String, account: String) throws(NKClientIdentityError) -> Data? {
        let query = query(kSecClassGenericPassword, [kSecAttrService: service, kSecAttrAccount: account, kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne])
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)

        switch status {
        case errSecSuccess:
            return result as? Data
        case errSecItemNotFound:
            return nil
        default:
            throw NKClientIdentityError(keychainStatus: status)
        }
    }

    func setData(_ data: Data, service: String, account: String) throws(NKClientIdentityError) {
        let match = query(kSecClassGenericPassword, [kSecAttrService: service, kSecAttrAccount: account])
        var status = SecItemUpdate(match as CFDictionary, [kSecValueData: data] as CFDictionary)

        if status == errSecItemNotFound {
            var add = match
            add[kSecValueData] = data
            add[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            status = SecItemAdd(add as CFDictionary, nil)
        }

        guard status == errSecSuccess else { throw NKClientIdentityError(keychainStatus: status) }
    }

    func deleteData(service: String, account: String?) throws(NKClientIdentityError) {
        var attributes: [CFString: Any] = [kSecAttrService: service]
        attributes[kSecAttrAccount] = account

        let status = SecItemDelete(query(kSecClassGenericPassword, attributes) as CFDictionary)

        guard status == errSecSuccess || status == errSecItemNotFound else { throw NKClientIdentityError(keychainStatus: status) }
    }
}

#if DEBUG

///
/// A keychain in memory, for tests of ``NKClientIdentityStore`` without keychain entitlements.
///
final class NKInMemoryClientIdentityKeychain: NKClientIdentityKeychain, @unchecked Sendable {
    private let lock = NSLock()
    private var identities: [String: SecIdentity] = [:]
    private var items: [String: [String: Data]] = [:]
    private var failure: OSStatus?

    /// Makes every operation fail with this status, e.g. `errSecInteractionNotAllowed` for a locked keychain.
    func fail(with status: OSStatus?) {
        lock.perform { failure = status }
    }

    var identityCount: Int {
        lock.perform { identities.count }
    }

    private func check() throws(NKClientIdentityError) {
        if let status = lock.perform({ failure }) {
            throw NKClientIdentityError(keychainStatus: status)
        }
    }

    func addIdentity(_ identity: SecIdentity, label: String) throws(NKClientIdentityError) {
        try check()
        lock.perform { identities[label] = identity }
    }

    func identity(label: String) throws(NKClientIdentityError) -> SecIdentity? {
        try check()

        return lock.perform { identities[label] }
    }

    func deleteIdentity(label: String) throws(NKClientIdentityError) {
        try check()
        lock.perform { identities[label] = nil }
    }

    func identityLabels(prefix: String) throws(NKClientIdentityError) -> [String] {
        try check()

        return lock.perform { identities.keys.filter { $0.hasPrefix(prefix) } }
    }

    func data(service: String, account: String) throws(NKClientIdentityError) -> Data? {
        try check()

        return lock.perform { items[service]?[account] }
    }

    func setData(_ data: Data, service: String, account: String) throws(NKClientIdentityError) {
        try check()
        lock.perform { items[service, default: [:]][account] = data }
    }

    func deleteData(service: String, account: String?) throws(NKClientIdentityError) {
        try check()

        lock.perform {
            if let account {
                items[service]?[account] = nil
            } else {
                items[service] = nil
            }
        }
    }
}

#endif

#endif
