// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

#if os(iOS) || os(visionOS)

import Foundation
import Security

///
/// The keychain items of an ``NKClientIdentityStore``: identities, their intermediate certificates and the bindings.
/// It doesn't lock, as the store changes several items in one step under its own lock.
///
struct NKClientIdentityStorage: Sendable {
    static let bindingsAccount = "bindings"

    let keychain: NKClientIdentityKeychain
    let labelPrefix: String
    let chainService: String
    let bindingsService: String

    init(keychain: NKClientIdentityKeychain, namespace: String) {
        self.keychain = keychain
        self.labelPrefix = namespace + ".identity."
        self.chainService = namespace + ".chain"
        self.bindingsService = namespace + ".bindings"
    }

    // MARK: - Identities

    func label(for fingerprint: String) -> String {
        labelPrefix + fingerprint
    }

    ///
    /// Stores the identity and its intermediate certificates, and returns them as stored.
    ///
    func save(_ credential: NKClientIdentityCredential, fingerprint: String) throws(NKClientIdentityError) -> NKClientIdentityCredential {
        try keychain.addIdentity(credential.identity, label: label(for: fingerprint))

        // A copy of the certificate without its chain must not strip the chain accounts already present.
        let storedChain = try keychain.data(service: chainService, account: fingerprint)

        if storedChain == nil || credential.intermediates.isEmpty == false {
            try keychain.setData(Self.encode(credential.intermediates), service: chainService, account: fingerprint)
        }

        guard let stored = try self.credential(fingerprint: fingerprint) else { throw .noIdentity }

        return stored
    }

    func credential(fingerprint: String) throws(NKClientIdentityError) -> NKClientIdentityCredential? {
        guard let identity = try keychain.identity(label: label(for: fingerprint)) else { return nil }

        var certificate: SecCertificate?
        SecIdentityCopyCertificate(identity, &certificate)

        guard let certificate else { return nil }

        let chain = try keychain.data(service: chainService, account: fingerprint) ?? Data()

        return NKClientIdentityCredential(identity: identity, certificate: certificate, intermediates: Self.decode(chain))
    }

    /// Deletes the identities nothing is bound to.
    func deleteIdentities(notIn bindings: NKClientIdentityBindings) throws(NKClientIdentityError) {
        let referenced = bindings.referencedFingerprints

        for label in try keychain.identityLabels(prefix: labelPrefix) {
            let fingerprint = String(label.dropFirst(labelPrefix.count))

            if referenced.contains(fingerprint) == false {
                try deleteIdentity(fingerprint: fingerprint)
            }
        }
    }

    private func deleteIdentity(fingerprint: String) throws(NKClientIdentityError) {
        try keychain.deleteIdentity(label: label(for: fingerprint))
        try keychain.deleteData(service: chainService, account: fingerprint)
    }

    private static func encode(_ certificates: [SecCertificate]) -> Data {
        (try? JSONEncoder().encode(certificates.map { SecCertificateCopyData($0) as Data })) ?? Data()
    }

    private static func decode(_ data: Data) -> [SecCertificate] {
        ((try? JSONDecoder().decode([Data].self, from: data)) ?? []).compactMap { SecCertificateCreateWithData(nil, $0 as CFData) }
    }

    // MARK: - Bindings

    func loadBindings() throws(NKClientIdentityError) -> NKClientIdentityBindings {
        guard let data = try keychain.data(service: bindingsService, account: Self.bindingsAccount) else { return NKClientIdentityBindings() }

        // An unreadable item must not look empty, or garbage collection would delete every identity.
        guard let bindings = try? JSONDecoder().decode(NKClientIdentityBindings.self, from: data) else { throw .keychain(errSecDecode) }

        return bindings
    }

    func saveBindings(_ bindings: NKClientIdentityBindings) throws(NKClientIdentityError) {
        guard let data = try? JSONEncoder().encode(bindings) else { throw .keychain(errSecParam) }

        try keychain.setData(data, service: bindingsService, account: Self.bindingsAccount)
    }

    // MARK: - Removal

    func removeAll() throws(NKClientIdentityError) {
        for label in try keychain.identityLabels(prefix: labelPrefix) {
            try keychain.deleteIdentity(label: label)
        }

        try keychain.deleteData(service: chainService, account: nil)
        try keychain.deleteData(service: bindingsService, account: nil)
    }
}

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
}

#endif
