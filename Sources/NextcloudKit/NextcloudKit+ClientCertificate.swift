// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import Alamofire
import Foundation

public extension NextcloudKit {
    ///
    /// Starts new connections and TLS handshakes for the account, or for every account when `nil`, e.g. after its client certificate changed.
    ///
    /// The Alamofire sessions are replaced; background sessions can't be and stay. Running requests finish on the previous sessions,
    /// which ``dataSessionTasks(account:)`` still lists.
    ///
    func resetSessions(account: String? = nil) {
        let accounts = account.map { [$0] } ?? nkCommonInstance.nksessions.all.map(\.account)
        let nkCommonInstance = nkCommonInstance

        for account in accounts {
            nkCommonInstance.nksessions.update(account: account) { session in
                NKRetiringSessions.shared.retire(session.sessionData, account: account)
                NKRetiringSessions.shared.retire(session.sessionDataNoCache)

                return NKSession(resetting: session, nkCommonInstance: nkCommonInstance)
            }
        }
    }

    ///
    /// The unfinished tasks of the account's data session, including those still running on the sessions ``resetSessions(account:)`` replaced.
    ///
    /// shortcut: task identifiers are unique per session only, so a retired task can share one with a current task; tag tasks if cancels by identifier misfire.
    ///
    func dataSessionTasks(account: String) async -> (data: [URLSessionDataTask], upload: [URLSessionUploadTask], download: [URLSessionDownloadTask]) {
        // Looked up first, as the lookup may reset and retire the current session.
        let current = nkCommonInstance.nksessions.session(forAccount: account)?.sessionData
        var result: (data: [URLSessionDataTask], upload: [URLSessionUploadTask], download: [URLSessionDownloadTask]) = ([], [], [])

        for session in NKRetiringSessions.shared.sessions(account: account) + [current].compactMap({ $0 }) {
            let tasks = await session.session.tasks

            result.data += tasks.0
            result.upload += tasks.1
            result.download += tasks.2
        }

        return result
    }

    ///
    /// The session for requests without credentials about an account. It is the account's own when that has a client certificate,
    /// as ``unauthorizedSession`` might present the one of another account on the server.
    ///
    internal func unauthorizedSession(presentingCertificateOf account: String?) -> Alamofire.Session {
        #if os(iOS) || os(visionOS)
        if let account, nkCommonInstance.clientIdentityStore?.identity(forAccount: account) != nil,
           let session = nkCommonInstance.nksessions.session(forAccount: account) {
            return session.sessionDataNoCache
        }
        #endif

        return unauthorizedSession
    }
}

#if os(iOS) || os(visionOS)

public extension NextcloudKit {
    ///
    /// Sets up NextcloudKit like ``setup(groupIdentifier:delegate:memoryCapacity:diskCapacity:removeAllCachedResponses:)``
    /// and lets the store answer the client certificate challenges of all sessions. Other challenges still go to the delegate.
    ///
    /// A `nil` store or client certificate delegate keeps one set earlier. Sessions start over when the store's identities change, in this or another process.
    ///
    /// - Parameter clientCertificateDelegate: The app's side of client certificates, held strongly; `nil` in extensions.
    ///
    func setup(groupIdentifier: String? = nil,
               delegate: NextcloudKitDelegate? = nil,
               memoryCapacity: Int = 30,
               diskCapacity: Int = 500,
               removeAllCachedResponses: Bool = false,
               clientIdentityStore: NKClientIdentityStore?,
               clientCertificateDelegate: NKClientCertificateDelegate?) {
        setup(groupIdentifier: groupIdentifier, delegate: delegate, memoryCapacity: memoryCapacity, diskCapacity: diskCapacity, removeAllCachedResponses: removeAllCachedResponses)

        if let clientCertificateDelegate {
            (nkCommonInstance.clientIdentityStore ?? clientIdentityStore)?.delegate = clientCertificateDelegate
        }

        guard let clientIdentityStore, nkCommonInstance.clientIdentityStoreBox.set(clientIdentityStore) else { return }

        nkCommonInstance.nksessions.setWillLookUpSession { [weak self] in
            self?.resetSessionsIfClientIdentitiesChanged()
        }

        let observer = Unmanaged.passUnretained(self).toOpaque()

        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), observer, { _, observer, _, _, _ in
            guard let observer else { return }

            Unmanaged<NextcloudKit>.fromOpaque(observer).takeUnretainedValue().resetSessionsIfClientIdentitiesChanged()
        }, clientIdentityStore.changeNotificationName as CFString, nil, .deliverImmediately)
    }

    ///
    /// Starts new connections everywhere when the store changed since the last check, in this or another process.
    ///
    internal func resetSessionsIfClientIdentitiesChanged() {
        nkCommonInstance.clientIdentityStoreBox.startOverIfChanged {
            nkLog(info: "Client certificates changed, starting new connections")

            resetSessions()
            resetUnauthorizedSession()
        }
    }

    ///
    /// Tells the app about a failed status check that is, or may be, about the account's client certificate.
    ///
    /// Nextcloud never answers `status.php` with 403, so there it comes from a proxy, e.g. Cloudflare, which wants a certificate if it asked for one.
    ///
    internal func reportClientCertificateProblem(_ error: NKError, account: String?) {
        guard let account,
              let delegate = nkCommonInstance.clientIdentityStore?.delegate,
              error.isClientCertificateError || (error.kind == .forbidden && error.hostRequestedClientCertificate) else {
            return
        }

        nkLog(error: "Client certificate problem of \(account): \(error.logDescription)")

        Task { @MainActor in
            delegate.clientCertificateProblem(error, account: account)
        }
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
