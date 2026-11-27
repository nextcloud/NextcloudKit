// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG && (os(iOS) || os(visionOS))

import Foundation
import Security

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
