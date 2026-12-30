// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

#if os(iOS) || os(visionOS)

import Foundation

public extension NKClientIdentityStore {
    ///
    /// Removes the client certificate of an account the app removed. Call it for every account, also those without a certificate.
    ///
    /// When removing several accounts, take each off ``NKClientCertificateDelegate/allAccounts()`` before reporting the next, or they hand the certificate to each other.
    ///
    /// Accounts on the same server that relied on the certificate without one of their own keep it.
    /// A removal that fails is finished by ``finishAccountRemovals()`` at the next launch.
    ///
    func accountRemoved(_ account: String, identity removal: NKClientIdentityRemoval = .delete) {
        switch removal {
        case .delete:
            removeBinding(ofRemovedAccount: account, deleteIdentity: true)

        case .keepForServer:
            removeBinding(ofRemovedAccount: account, deleteIdentity: false)

        case .deferred:
            // Uses up this launch's cleanup, so that the first session or login doesn't delete the certificate during the wipe.
            finishAccountRemovals()
            pendingRemovals.set(true, account: account)
        }
    }

    ///
    /// Finishes the removals of accounts that are gone, e.g. after the app ended during a remote wipe, and deletes the identities of unfinished logins.
    ///
    /// NextcloudKit calls it at the first `appendSession(account:…)` and when its login opens. Later calls do nothing, as another window may be in the middle of a remote wipe.
    ///
    func finishAccountRemovals() {
        guard let delegate, pendingRemovals.startFinishing() else { return }

        let accounts = Set(delegate.allAccounts().map(\.account))

        for (account, deleteIdentity) in pendingRemovals.all {
            if accounts.contains(account) {
                // Added again since, with a binding of its own.
                pendingRemovals.set(nil, account: account)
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

    private func removeBinding(ofRemovedAccount account: String, deleteIdentity: Bool) {
        do {
            try handOverIdentity(ofRemovedAccount: account)
            try unbind(account: account, deleteIdentity: deleteIdentity)
            pendingRemovals.set(nil, account: account)
        } catch {
            nkLog(error: "Removing the client certificate of \(account) failed: \(error)")
            pendingRemovals.set(deleteIdentity, account: account)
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
}

///
/// Removed accounts whose binding is still to be removed, with whether to delete the identity. Kept outside the keychain, which may be what failed.
///
final class NKPendingAccountRemovals: @unchecked Sendable {
    private let defaults: UserDefaults
    private let key: String
    private let lock = NSLock()
    private var hasStartedFinishing = false

    init(defaults: UserDefaults, key: String) {
        self.defaults = defaults
        self.key = key
    }

    var all: [String: Bool] {
        defaults.dictionary(forKey: key) as? [String: Bool] ?? [:]
    }

    /// Records a removal to finish at the next launch, or clears it with `nil`.
    func set(_ deleteIdentity: Bool?, account: String) {
        lock.lock()
        defer { lock.unlock() }

        var removals = all

        guard removals[account] != deleteIdentity else { return }

        removals[account] = deleteIdentity
        defaults.set(removals, forKey: key)
    }

    /// Whether this is the first call in this process.
    func startFinishing() -> Bool {
        lock.lock()
        defer { lock.unlock() }

        defer { hasStartedFinishing = true }

        return hasStartedFinishing == false
    }
}

#endif
