// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

///
/// Which identity is presented to which host, stored as one keychain item.
///
struct NKClientIdentityBindings: Codable, Equatable, Sendable {
    struct AccountBinding: Codable, Equatable, Sendable {
        var fingerprint: String

        /// `host:port`
        var host: String
    }

    ///
    /// An identity imported during a login, or not bound yet, presented to the hosts the login went through.
    ///
    struct LoginAttempt: Codable, Equatable, Sendable {
        var fingerprint: String

        /// `host:port`
        var hosts: [String]
        var date: Date
    }

    var accounts: [String: AccountBinding] = [:]

    /// `host:port` to fingerprint, for identities of removed accounts.
    var hosts: [String: String] = [:]

    var loginAttempts: [LoginAttempt] = []

    ///
    /// The fingerprints to try for a challenge from the host, best first: the account's own, the latest login attempts, host bindings, then other accounts on that host.
    ///
    func candidates(for host: NKClientCertificateHost, account: String?, allowedHosts: Set<NKClientCertificateHost> = []) -> [String] {
        let key = host.description
        var result: [String] = []

        if let account, let binding = accounts[account], binding.host == key || allowedHosts.contains(host) {
            result.append(binding.fingerprint)
        }

        result += loginAttempts.filter { $0.hosts.contains(key) }.sorted { $0.date > $1.date }.map(\.fingerprint)

        if let fingerprint = hosts[key] {
            result.append(fingerprint)
        }

        result += accounts.filter { $0.key != account && $0.value.host == key }.sorted { $0.key < $1.key }.map(\.value.fingerprint)

        var seen = Set<String>()

        return result.filter { seen.insert($0).inserted }
    }

    var referencedFingerprints: Set<String> {
        Set(accounts.values.map(\.fingerprint) + hosts.values + loginAttempts.map(\.fingerprint))
    }

    mutating func removeLoginAttempts(olderThan date: Date) {
        loginAttempts.removeAll { $0.date < date }
    }

    mutating func removeAll(fingerprint: String) {
        accounts = accounts.filter { $0.value.fingerprint != fingerprint }
        hosts = hosts.filter { $0.value != fingerprint }
        loginAttempts.removeAll { $0.fingerprint == fingerprint }
    }
}
