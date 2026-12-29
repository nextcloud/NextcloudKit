// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

#if os(iOS) || os(visionOS)

import Foundation
import Security

///
/// Keeps client certificates (identities) in the keychain and answers TLS client certificate challenges with them.
///
/// An identity is presented only to the host and port it's bound to: through an account, a host binding, a login attempt
/// or the account's allowed hosts. Other hosts never see it.
/// Every change bumps ``generation`` in the app group and posts a Darwin notification, so all processes start new connections.
///
public final class NKClientIdentityStore: @unchecked Sendable {
    static let defaultNamespace = "com.nextcloud.mtls"
    static let bindingsAccount = "bindings"

    /// Login attempts, and imports never bound, are removed after this.
    static let loginAttemptLifetime: TimeInterval = 24 * 60 * 60

    struct ImportedIdentity {
        let identity: SecIdentity
        let certificate: SecCertificate
        let intermediates: [SecCertificate]
    }

    enum Resolution {
        case identity(SecIdentity, intermediates: [SecCertificate], fingerprint: String)
        case none
        case locked
    }

    let keychain: NKClientIdentityKeychain
    let changeNotificationName: String
    let labelPrefix: String
    let chainService: String
    let bindingsService: String
    private let generationKey: String
    private let pendingRemovalsKey: String
    private let defaults: UserDefaults?
    private let now: @Sendable () -> Date
    private let lock = NSRecursiveLock()
    private var delegateStorage: NKClientCertificateDelegate?
    private var hasFinishedAccountRemovals = false
    private var allowedHosts: [String: Set<NKClientCertificateHost>] = [:]

    /// The certificate authorities each host named at its last challenge in this process.
    private var acceptedAuthorities: [NKClientCertificateHost: [Data]] = [:]
    private var inMemoryGeneration = 0

    ///
    /// - Parameters:
    ///   - accessGroup: The keychain access group the app shares with its extensions. When `nil`, the first group of the entitlements.
    ///   - groupIdentifier: The app group in which ``generation`` is shared with the extensions.
    ///   - namespace: Prefixes the store's keychain items and generation, so tests can use a store that never touches the app's own.
    ///     It must not start with another store's namespace followed by `.identity.`, or that store's ``removeAll()`` and cleanup delete its identities.
    ///
    public convenience init(accessGroup: String?, groupIdentifier: String? = nil, namespace: String = "com.nextcloud.mtls") {
        self.init(keychain: NKSystemClientIdentityKeychain(accessGroup: accessGroup), groupIdentifier: groupIdentifier, namespace: namespace)
    }

    convenience init(keychain: NKClientIdentityKeychain, groupIdentifier: String?, namespace: String = defaultNamespace, now: @escaping @Sendable () -> Date = { Date() }) {
        self.init(keychain: keychain,
                  defaults: groupIdentifier.flatMap { UserDefaults(suiteName: $0) } ?? .standard,
                  changeNotificationName: namespace + ".changed." + (groupIdentifier ?? "default"),
                  namespace: namespace,
                  now: now)
    }

    /// - Parameter defaults: Where ``generation`` is kept; in memory when `nil`.
    private init(keychain: NKClientIdentityKeychain, defaults: UserDefaults?, changeNotificationName: String, namespace: String, now: @escaping @Sendable () -> Date) {
        self.keychain = keychain
        self.defaults = defaults
        self.changeNotificationName = changeNotificationName
        self.labelPrefix = namespace + ".identity."
        self.chainService = namespace + ".chain"
        self.bindingsService = namespace + ".bindings"
        self.generationKey = namespace + ".generation"
        self.pendingRemovalsKey = namespace + ".pendingRemovals"
        self.now = now
    }

    #if DEBUG
    /// A store whose identities and bindings live in memory, for tests of code that uses a store.
    /// Without a group, so does its generation, and removals to finish later aren't recorded.
    public static func inMemory(groupIdentifier: String? = nil) -> NKClientIdentityStore {
        let namespace = defaultNamespace + ".inmemory"

        guard let groupIdentifier else {
            return NKClientIdentityStore(keychain: NKInMemoryClientIdentityKeychain(),
                                         defaults: nil,
                                         changeNotificationName: namespace + ".changed." + UUID().uuidString,
                                         namespace: namespace,
                                         now: { Date() })
        }

        return NKClientIdentityStore(keychain: NKInMemoryClientIdentityKeychain(), groupIdentifier: groupIdentifier, namespace: namespace)
    }
    #endif

    // MARK: - Delegate

    ///
    /// The app's side of client certificates, or `nil` in extensions.
    ///
    var delegate: NKClientCertificateDelegate? {
        get {
            lock.lock()
            defer { lock.unlock() }

            return delegateStorage
        }
        set {
            lock.lock()
            defer { lock.unlock() }

            delegateStorage = newValue
        }
    }

    // MARK: - Generation

    ///
    /// Changes whenever identities or bindings change, in any process of the app group.
    ///
    public var generation: Int {
        if let defaults {
            return defaults.integer(forKey: generationKey)
        }

        lock.lock()
        defer { lock.unlock() }

        return inMemoryGeneration
    }

    private func didChange() {
        if let defaults {
            defaults.set(generation &+ 1, forKey: generationKey)
        } else {
            lock.lock()
            inMemoryGeneration &+= 1
            lock.unlock()
        }

        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName(changeNotificationName as CFString), nil, nil, true)
    }

    // MARK: - Import

    ///
    /// Imports the identity of a PKCS #12 file with its intermediate certificates.
    ///
    /// Bind it with ``bind(_:account:serverURL:)`` or ``setLoginAttempt(_:hosts:)``. Identities never bound are removed after a day.
    ///
    @discardableResult
    public func importPKCS12(_ data: Data, password: String) throws(NKClientIdentityError) -> NKClientIdentity {
        let imported = try Self.parsePKCS12(data, password: password)
        let fingerprint = NKClientIdentity.fingerprint(of: imported.certificate)
        let label = self.label(for: fingerprint)

        lock.lock()
        defer { lock.unlock() }

        try keychain.addIdentity(imported.identity, label: label)

        // A copy of the certificate without its chain must not strip the chain accounts already present.
        var intermediates = imported.intermediates

        if intermediates.isEmpty, let stored = try keychain.data(service: chainService, account: fingerprint) {
            intermediates = Self.decode(stored)
        } else {
            try keychain.setData(Self.encode(intermediates), service: chainService, account: fingerprint)
        }

        guard try keychain.identity(label: label) != nil else { throw .noIdentity }

        var bindings = try loadBindings()

        if let index = bindings.loginAttempts.firstIndex(where: { $0.fingerprint == fingerprint }) {
            bindings.loginAttempts[index].date = now()
        } else if bindings.referencedFingerprints.contains(fingerprint) == false {
            bindings.loginAttempts.append(.init(fingerprint: fingerprint, hosts: [], date: now()))
        }

        try collectGarbage(bindings)

        return NKClientIdentity(certificate: imported.certificate, hasIntermediates: intermediates.isEmpty == false)
    }

    static func parsePKCS12(_ data: Data, password: String) throws(NKClientIdentityError) -> ImportedIdentity {
        var items: CFArray?
        let status = SecPKCS12Import(data as CFData, [kSecImportExportPassphrase as String: password] as CFDictionary, &items)

        guard status == errSecSuccess else { throw NKClientIdentityError(importStatus: status, password: password) }

        let entries = items as? [[String: Any]] ?? []
        let identities: [SecIdentity] = entries.compactMap { entry in
            guard let value = entry[kSecImportItemIdentity as String], CFGetTypeID(value as CFTypeRef) == SecIdentityGetTypeID() else { return nil }

            // swiftlint:disable:next force_cast
            return (value as! SecIdentity)
        }

        guard identities.count < 2 else { throw .multipleIdentities }

        guard let identity = identities.first else { throw .noIdentity }

        var certificate: SecCertificate?
        SecIdentityCopyCertificate(identity, &certificate)

        guard let certificate else { throw .noIdentity }

        let chain = entries.flatMap { $0[kSecImportItemCertChain as String] as? [SecCertificate] ?? [] }

        return ImportedIdentity(identity: identity, certificate: certificate, intermediates: orderedIntermediates(for: certificate, from: chain))
    }

    ///
    /// The certificates from the one that issued the leaf upwards, without the leaf and without a self-signed root.
    ///
    static func orderedIntermediates(for leaf: SecCertificate, from certificates: [SecCertificate]) -> [SecCertificate] {
        var pool: [(certificate: SecCertificate, names: NKCertificateDERReader)] = []
        var seen: Set<Data> = [SecCertificateCopyData(leaf) as Data]

        for certificate in certificates {
            let der = SecCertificateCopyData(certificate) as Data

            if seen.insert(der).inserted, let names = NKCertificateDERReader(der: der) {
                pool.append((certificate, names))
            }
        }

        var result: [SecCertificate] = []
        var current = NKCertificateDERReader(der: SecCertificateCopyData(leaf) as Data)

        while let names = current, names.issuer != names.subject,
              let index = pool.firstIndex(where: { $0.names.subject == names.issuer }) {
            let issuer = pool.remove(at: index)

            guard issuer.names.issuer != issuer.names.subject else { break }

            result.append(issuer.certificate)
            current = issuer.names
        }

        return result
    }

    // MARK: - Bindings

    ///
    /// Presents the identity to the server's host and port for the account's requests.
    ///
    /// The account's previous identity is removed unless something else is still bound to it.
    /// So are the identity kept for the host and the other login attempts on it, such as certificates the server rejected during the login.
    ///
    public func bind(_ fingerprint: String, account: String, serverURL: URL) throws(NKClientIdentityError) {
        guard let host = NKClientCertificateHost(url: serverURL) else { throw .keychain(errSecParam) }

        lock.lock()
        defer { lock.unlock() }

        var bindings = try loadBindings()
        bindings.accounts[account] = .init(fingerprint: fingerprint, host: host.description)
        bindings.loginAttempts.removeAll { $0.fingerprint == fingerprint || $0.hosts.contains(host.description) }

        // shortcut: also drops a certificate kept for another account on this host, which then imports it again; keep the account with host bindings if that hurts.
        bindings.hosts[host.description] = nil

        try collectGarbage(bindings)
    }

    ///
    /// Removes the account's binding.
    ///
    /// - Parameter deleteIdentity: Whether the identity is deleted, unless something else is still bound to it.
    ///   When `false`, it stays bound to the account's host, so logging in again needs no import, e.g. after the server revoked the account's password.
    ///
    package func unbind(account: String, deleteIdentity: Bool) throws(NKClientIdentityError) {
        lock.lock()
        defer { lock.unlock() }

        var bindings = try loadBindings()

        guard let binding = bindings.accounts.removeValue(forKey: account) else { return }

        if deleteIdentity == false {
            bindings.hosts[binding.host] = binding.fingerprint
        }

        allowedHosts[account] = nil

        try collectGarbage(bindings)
    }

    ///
    /// Presents the identity to these hosts for requests of no account during a login: the entered address, the login page, the poll endpoint and the server it returns.
    ///
    /// Calling it again for the same identity adds hosts. Bind the identity once the account exists; the attempt is removed after a day otherwise.
    /// Other login attempts and the identity kept for these hosts no longer go to them, so the certificate just imported is the one presented.
    ///
    public func setLoginAttempt(_ fingerprint: String, hosts: [URL]) throws(NKClientIdentityError) {
        let keys = hosts.compactMap { NKClientCertificateHost(url: $0)?.description }

        lock.lock()
        defer { lock.unlock() }

        var bindings = try loadBindings()

        // Attempts left without hosts held certificates this one replaces, so they go.
        bindings.loginAttempts = bindings.loginAttempts.compactMap { attempt in
            guard attempt.fingerprint != fingerprint, attempt.hosts.contains(where: keys.contains) else { return attempt }

            var attempt = attempt
            attempt.hosts.removeAll { keys.contains($0) }

            return attempt.hosts.isEmpty ? nil : attempt
        }

        for key in keys where bindings.hosts[key] != fingerprint {
            bindings.hosts[key] = nil
        }

        let index = bindings.loginAttempts.firstIndex { $0.fingerprint == fingerprint } ?? {
            bindings.loginAttempts.append(.init(fingerprint: fingerprint, hosts: [], date: now()))
            return bindings.loginAttempts.count - 1
        }()

        for key in keys where bindings.loginAttempts[index].hosts.contains(key) == false {
            bindings.loginAttempts[index].hosts.append(key)
        }

        bindings.loginAttempts[index].date = now()

        try collectGarbage(bindings)
    }

    ///
    /// Also presents the account's identity to these hosts in this process, e.g. to the document server of Nextcloud Office.
    ///
    public func setAllowedHosts(_ urls: [URL], forAccount account: String) {
        lock.lock()
        defer { lock.unlock() }

        allowedHosts[account] = Set(urls.compactMap { NKClientCertificateHost(url: $0) })
    }

    ///
    /// Also presents the account's identity to the editor at `link` and to the account's Nextcloud Office servers (Collabora only, see `richDocumentsServers`), which may be hosted elsewhere.
    ///
    public func allowEditorHosts(of link: URL, capabilities: NKCapabilities.Capabilities?, forAccount account: String) {
        setAllowedHosts([link] + (capabilities?.richDocumentsServers ?? []), forAccount: account)
    }

    ///
    /// Whether the identity is only presented for a login, so it is deleted after a day unless it is bound to an account.
    ///
    package func isLoginAttempt(_ fingerprint: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }

        return (try? loadBindings())?.loginAttempts.contains { $0.fingerprint == fingerprint } ?? false
    }

    // MARK: - Removed accounts

    ///
    /// Removes the client certificate of an account the app removed. Call it for every account, also those without a certificate.
    ///
    /// When removing several accounts, take each off ``NKClientCertificateDelegate/allAccounts()`` before reporting the next, or they hand the certificate to each other.
    ///
    /// Accounts on the same server that relied on the certificate without one of their own keep it.
    /// A removal that fails is finished by ``finishAccountRemovals()`` at the next launch.
    ///
    public func accountRemoved(_ account: String, identity removal: NKClientIdentityRemoval = .delete) {
        switch removal {
        case .delete:
            removeBinding(ofRemovedAccount: account, deleteIdentity: true)

        case .keepForServer:
            removeBinding(ofRemovedAccount: account, deleteIdentity: false)

        case .deferred:
            setPendingRemoval(account: account, deleteIdentity: true)
        }
    }

    ///
    /// Finishes the removals of accounts that are gone, e.g. after the app ended during a remote wipe, and deletes the identities of unfinished logins.
    ///
    /// Call it when the app starts, once its accounts are loaded. Later calls do nothing, as another window may be in the middle of a remote wipe.
    ///
    public func finishAccountRemovals() {
        guard let delegate, startFinishingAccountRemovals() else { return }

        let accounts = Set(delegate.allAccounts().map(\.account))

        for (account, deleteIdentity) in pendingRemovals {
            if accounts.contains(account) {
                // Added again since, with a binding of its own.
                setPendingRemoval(account: account, deleteIdentity: nil)
            } else {
                removeBinding(ofRemovedAccount: account, deleteIdentity: deleteIdentity)
            }
        }

        do {
            // Only logged: a database that can't be read looks like an app without accounts.
            for account in try loadBindings().accounts.keys where accounts.contains(account) == false {
                nkLog(error: "The client certificate of \(account) is still stored, but the app has no such account")
            }

            try removeUnusedIdentities()
        } catch {
            nkLog(error: "Deleting unused client certificates failed: \(error)")
        }
    }

    private func startFinishingAccountRemovals() -> Bool {
        lock.lock()
        defer { lock.unlock() }

        defer { hasFinishedAccountRemovals = true }

        return hasFinishedAccountRemovals == false
    }

    private func removeBinding(ofRemovedAccount account: String, deleteIdentity: Bool) {
        do {
            try handOverIdentity(ofRemovedAccount: account)
            try unbind(account: account, deleteIdentity: deleteIdentity)
            setPendingRemoval(account: account, deleteIdentity: nil)
        } catch {
            nkLog(error: "Removing the client certificate of \(account) failed: \(error)")
            setPendingRemoval(account: account, deleteIdentity: deleteIdentity)
        }
    }

    ///
    /// Binds the identity of a removed account to the remaining accounts on its server that would be left without one.
    ///
    private func handOverIdentity(ofRemovedAccount account: String) throws(NKClientIdentityError) {
        guard let delegate, let fingerprint = identity(forAccount: account)?.fingerprint else { return }

        // The app may still list the removed account.
        let others = delegate.allAccounts().filter { $0.account != account }
        let hostsWithIdentity = Set(others.filter { identity(forAccount: $0.account) != nil }.compactMap { NKClientCertificateHost(url: $0.serverURL) })

        for other in others {
            guard let host = NKClientCertificateHost(url: other.serverURL),
                  hostsWithIdentity.contains(host) == false,
                  identity(for: other.serverURL, account: other.account)?.fingerprint == fingerprint else {
                continue
            }

            try bind(fingerprint, account: other.account, serverURL: other.serverURL)
        }
    }

    ///
    /// Removed accounts whose binding is still to be removed, with whether to delete the identity. Kept outside the keychain, which may be what failed.
    ///
    var pendingRemovals: [String: Bool] {
        defaults?.dictionary(forKey: pendingRemovalsKey) as? [String: Bool] ?? [:]
    }

    /// Records a removal to finish at the next launch, or clears it with `nil`.
    private func setPendingRemoval(account: String, deleteIdentity: Bool?) {
        lock.lock()
        defer { lock.unlock() }

        var removals = pendingRemovals

        guard removals[account] != deleteIdentity else { return }

        removals[account] = deleteIdentity
        defaults?.set(removals, forKey: pendingRemovalsKey)
    }

    // MARK: - Removal

    ///
    /// Deletes the identities nothing is bound to any more, e.g. of a login that was never finished.
    ///
    func removeUnusedIdentities() throws(NKClientIdentityError) {
        lock.lock()
        defer { lock.unlock() }

        try deleteIdentities(notIn: loadBindings())
    }

    ///
    /// Deletes every identity and binding of the store, e.g. when the app is reset.
    ///
    public func removeAll() throws(NKClientIdentityError) {
        lock.lock()
        defer { lock.unlock() }

        for label in try keychain.identityLabels(prefix: labelPrefix) {
            try keychain.deleteIdentity(label: label)
        }

        try keychain.deleteData(service: chainService, account: nil)
        try keychain.deleteData(service: bindingsService, account: nil)
        allowedHosts.removeAll()
        didChange()
    }

    // MARK: - Queries

    ///
    /// The identity bound to the account.
    ///
    public func identity(forAccount account: String) -> NKClientIdentity? {
        lock.lock()
        defer { lock.unlock() }

        guard let binding = try? loadBindings().accounts[account] else { return nil }

        return try? loadIdentity(fingerprint: binding.fingerprint)
    }

    ///
    /// The identity a challenge from this server's host would be answered with, going by the certificate authorities it named last.
    ///
    public func identity(for url: URL, account: String? = nil) -> NKClientIdentity? {
        guard let host = NKClientCertificateHost(url: url), case .identity(let identity, let intermediates, _) = resolution(for: host, distinguishedNames: nil, account: account) else { return nil }

        var certificate: SecCertificate?
        SecIdentityCopyCertificate(identity, &certificate)

        return certificate.map { NKClientIdentity(certificate: $0, hasIntermediates: intermediates.isEmpty == false) }
    }

    public func identity(fingerprint: String) -> NKClientIdentity? {
        lock.lock()
        defer { lock.unlock() }

        return try? loadIdentity(fingerprint: fingerprint)
    }

    private func loadIdentity(fingerprint: String) throws(NKClientIdentityError) -> NKClientIdentity? {
        guard let credential = try loadCredential(fingerprint: fingerprint) else { return nil }

        return NKClientIdentity(certificate: credential.certificate, hasIntermediates: credential.intermediates.isEmpty == false)
    }

    // MARK: - Challenges

    ///
    /// Answers a client certificate challenge with the identity bound to its host and port, or with default handling when there is none.
    ///
    /// The account's own identity comes first, or else the one imported for a login, whatever certificate authorities the server names.
    /// Those authorities choose among the host bindings and other accounts on the host. A locked keychain cancels the challenge rather than continuing without a certificate.
    ///
    public func resolve(_ challenge: URLAuthenticationChallenge, account: String?) -> (disposition: URLSession.AuthChallengeDisposition, credential: URLCredential?) {
        let space = challenge.protectionSpace

        guard space.authenticationMethod == NSURLAuthenticationMethodClientCertificate else { return (.performDefaultHandling, nil) }

        let host = NKClientCertificateHost(host: space.host, port: space.port)

        switch resolution(for: host, distinguishedNames: space.distinguishedNames ?? [], account: account) {
        case .identity(let identity, let intermediates, let fingerprint):
            NKClientCertificateChallengeLog.shared.recordChallenge(host: host, presentedFingerprint: fingerprint)

            return (.useCredential, URLCredential(identity: identity, certificates: intermediates.isEmpty ? nil : intermediates, persistence: .forSession))

        case .none:
            NKClientCertificateChallengeLog.shared.recordChallenge(host: host, presentedFingerprint: nil)

            return (.performDefaultHandling, nil)

        case .locked:
            nkLog(error: "The keychain is locked, cancelling the client certificate challenge of \(host)")

            return (.cancelAuthenticationChallenge, nil)
        }
    }

    ///
    /// Answers a challenge of a web view or session: client certificates through ``resolve(_:account:)``,
    /// server certificates the system doesn't trust through `serverTrustEvaluator`, and anything else with default handling.
    ///
    public func answer(_ challenge: URLAuthenticationChallenge,
                       account: String?,
                       serverTrustEvaluator: (@Sendable (SecTrust, String) -> Bool)? = nil) -> (disposition: URLSession.AuthChallengeDisposition, credential: URLCredential?) {
        let space = challenge.protectionSpace

        switch space.authenticationMethod {
        case NSURLAuthenticationMethodClientCertificate:
            return resolve(challenge, account: account)

        case NSURLAuthenticationMethodServerTrust:
            guard let serverTrustEvaluator, let trust = space.serverTrust, SecTrustEvaluateWithError(trust, nil) == false else {
                return (.performDefaultHandling, nil)
            }

            guard serverTrustEvaluator(trust, space.host) else { return (.cancelAuthenticationChallenge, nil) }

            return (.useCredential, URLCredential(trust: trust))

        default:
            return (.performDefaultHandling, nil)
        }
    }

    ///
    /// - Parameter distinguishedNames: The certificate authorities a challenge names, or `nil` for those the host named last.
    ///
    func resolution(for host: NKClientCertificateHost, distinguishedNames: [Data]?, account: String?) -> Resolution {
        lock.lock()
        defer { lock.unlock() }

        let distinguishedNames = distinguishedNames ?? acceptedAuthorities[host] ?? []
        acceptedAuthorities[host] = distinguishedNames

        let bindings: NKClientIdentityBindings

        do {
            bindings = try loadBindings()
        } catch {
            return error.isKeychainLocked ? .locked : .none
        }

        let candidates = bindings.candidates(for: host, account: account, allowedHosts: account.flatMap { allowedHosts[$0] } ?? [])

        // The user picked these for the account or the login, so another account's certificate must not replace them.
        let own = account.flatMap { bindings.accounts[$0]?.fingerprint }
        let imported = bindings.loginAttempts.filter { $0.hosts.contains(host.description) }.max { $0.date < $1.date }?.fingerprint
        let chosen = candidates.first { $0 == own || $0 == imported }
        var fallback: Resolution?

        for fingerprint in candidates {
            let credential: (identity: SecIdentity, certificate: SecCertificate, intermediates: [SecCertificate])?

            do {
                credential = try loadCredential(fingerprint: fingerprint)
            } catch {
                if error.isKeychainLocked {
                    return .locked
                }

                continue
            }

            guard let credential else { continue }

            let resolution = Resolution.identity(credential.identity, intermediates: credential.intermediates, fingerprint: fingerprint)
            let issuers = Self.issuerNames(of: credential.certificate, intermediates: credential.intermediates)

            if fingerprint == chosen || distinguishedNames.isEmpty || issuers.contains(where: distinguishedNames.contains) {
                return resolution
            }

            fallback = fallback ?? resolution
        }

        return fallback ?? .none
    }

    ///
    /// The names a server may list as acceptable certificate authorities for this identity.
    ///
    static func issuerNames(of certificate: SecCertificate, intermediates: [SecCertificate]) -> [Data] {
        var names: [Data] = []

        if let leaf = NKCertificateDERReader(der: SecCertificateCopyData(certificate) as Data) {
            names.append(leaf.issuer)
        }

        for intermediate in intermediates {
            if let reader = NKCertificateDERReader(der: SecCertificateCopyData(intermediate) as Data) {
                names += [reader.subject, reader.issuer]
            }
        }

        return names
    }

    // MARK: - Storage

    func label(for fingerprint: String) -> String {
        labelPrefix + fingerprint
    }

    static func encode(_ certificates: [SecCertificate]) -> Data {
        certificates.reduce(into: Data()) { $0.append(SecCertificateCopyData($1) as Data) }
    }

    static func decode(_ data: Data) -> [SecCertificate] {
        NKCertificateDERReader.split(data).compactMap { SecCertificateCreateWithData(nil, $0 as CFData) }
    }

    private func loadCredential(fingerprint: String) throws(NKClientIdentityError) -> (identity: SecIdentity, certificate: SecCertificate, intermediates: [SecCertificate])? {
        guard let identity = try keychain.identity(label: label(for: fingerprint)) else { return nil }

        var certificate: SecCertificate?
        SecIdentityCopyCertificate(identity, &certificate)

        guard let certificate else { return nil }

        let chain = try keychain.data(service: chainService, account: fingerprint) ?? Data()

        return (identity, certificate, Self.decode(chain))
    }

    ///
    /// The bindings without expired login attempts.
    ///
    func loadBindings() throws(NKClientIdentityError) -> NKClientIdentityBindings {
        guard let data = try keychain.data(service: bindingsService, account: Self.bindingsAccount) else { return NKClientIdentityBindings() }

        // An unreadable item must not look empty, or garbage collection would delete every identity.
        guard var bindings = try? JSONDecoder().decode(NKClientIdentityBindings.self, from: data) else { throw .keychain(errSecDecode) }

        let oldest = now().addingTimeInterval(-Self.loginAttemptLifetime)
        bindings.loginAttempts.removeAll { $0.date < oldest }

        return bindings
    }

    private func saveBindings(_ bindings: NKClientIdentityBindings) throws(NKClientIdentityError) {
        guard let data = try? JSONEncoder().encode(bindings) else { throw .keychain(errSecParam) }

        try keychain.setData(data, service: bindingsService, account: Self.bindingsAccount)
    }

    ///
    /// Saves the bindings, which starts sessions over, then deletes the identities nothing is bound to.
    ///
    private func collectGarbage(_ bindings: NKClientIdentityBindings) throws(NKClientIdentityError) {
        try saveBindings(bindings)
        didChange()
        try deleteIdentities(notIn: bindings)
    }

    private func deleteIdentities(notIn bindings: NKClientIdentityBindings) throws(NKClientIdentityError) {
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

///
/// Shares the client identity store among all copies of an ``NKCommon``, including copies taken before the store was set.
///
final class NKClientIdentityStoreBox: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: NKClientIdentityStore?

    /// Guards ``seenGeneration``, and is held while connections start over. Recursive, as starting over may look up a session.
    private let generationLock = NSRecursiveLock()
    private var seenGeneration: Int?

    var store: NKClientIdentityStore? {
        lock.perform { storage }
    }

    ///
    /// Sets the store, unless one is set already, so a later setup without a store doesn't remove it.
    ///
    /// - Returns: Whether the store was set.
    ///
    func set(_ store: NKClientIdentityStore?) -> Bool {
        generationLock.lock()
        defer { generationLock.unlock() }

        return lock.perform {
            guard storage == nil, let store else { return false }

            storage = store
            seenGeneration = store.generation

            return true
        }
    }

    ///
    /// Runs `startOver` if the store changed since the last call. Concurrent calls wait for it, so none goes on with a connection from before the change.
    ///
    func startOverIfChanged(_ startOver: () -> Void) {
        generationLock.lock()
        defer { generationLock.unlock() }

        guard let generation = store?.generation, generation != seenGeneration else { return }

        seenGeneration = generation
        startOver()
    }
}

#endif
