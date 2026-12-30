// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import Alamofire
import Foundation

extension NextcloudKit {
    ///
    /// The session for requests without credentials about an account. It is the account's own when that has a client certificate,
    /// as ``unauthorizedSession`` might present the one of another account on the server.
    ///
    func unauthorizedSession(presentingCertificateOf account: String?) -> Alamofire.Session {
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
    /// and lets a store answer the client certificate challenges of all sessions. Other challenges still go to the delegate.
    ///
    /// Later calls keep the store, and a `nil` client certificate delegate keeps the one set earlier.
    /// Sessions start over when the store's identities change, in this or another process.
    ///
    /// - Parameters:
    ///   - clientIdentityStore: Pass one only to choose its keychain access group. By default, certificates go to the first group of the entitlements.
    ///   - clientCertificateDelegate: The app's side of client certificates, held strongly; `nil` in extensions.
    ///
    func setup(groupIdentifier: String? = nil,
               delegate: NextcloudKitDelegate? = nil,
               memoryCapacity: Int = 30,
               diskCapacity: Int = 500,
               removeAllCachedResponses: Bool = false,
               clientIdentityStore: NKClientIdentityStore? = nil,
               clientCertificateDelegate: NKClientCertificateDelegate?) {
        setup(groupIdentifier: groupIdentifier, delegate: delegate, memoryCapacity: memoryCapacity, diskCapacity: diskCapacity, removeAllCachedResponses: removeAllCachedResponses)

        let store = nkCommonInstance.clientIdentityStore ?? clientIdentityStore ?? NKClientIdentityStore(accessGroup: nil, groupIdentifier: groupIdentifier)

        if let clientCertificateDelegate {
            store.delegate = clientCertificateDelegate
        }

        guard nkCommonInstance.clientIdentityStoreBox.set(store) else { return }

        nkCommonInstance.nksessions.setWillLookUpSession { [weak self] in
            self?.resetSessionsIfClientIdentitiesChanged()
        }
    }

    ///
    /// Removes the client certificate of an account the app removed. See ``NKClientIdentityStore/accountRemoved(_:identity:)``.
    ///
    func accountRemoved(_ account: String, identity removal: NKClientIdentityRemoval = .delete) {
        nkCommonInstance.clientIdentityStore?.accountRemoved(account, identity: removal)
    }

    ///
    /// Answers a challenge of the app's own web view or `URLSession`: a client certificate challenge with the account's certificate,
    /// a server certificate the system doesn't trust through `serverTrustEvaluator`, and anything else with default handling.
    ///
    /// Until ``setup(groupIdentifier:delegate:memoryCapacity:diskCapacity:removeAllCachedResponses:clientIdentityStore:clientCertificateDelegate:)`` ran, every challenge gets default handling.
    ///
    /// - Parameters:
    ///   - challenge: The challenge a `WKNavigationDelegate` or `URLSessionDelegate` got.
    ///   - account: The account that is shown or used, if any.
    ///   - serverTrustEvaluator: Whether to trust the server certificate of a host although the system doesn't. By default, none is.
    ///
    func answer(_ challenge: URLAuthenticationChallenge,
                account: String?,
                serverTrustEvaluator: (@Sendable (SecTrust, String) -> Bool)? = nil) async -> (disposition: URLSession.AuthChallengeDisposition, credential: URLCredential?) {
        nkCommonInstance.clientIdentityStore?.answer(challenge, account: account, serverTrustEvaluator: serverTrustEvaluator) ?? (.performDefaultHandling, nil)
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
    /// Sets the store, unless one is set already.
    ///
    /// - Returns: Whether the store was set.
    ///
    func set(_ store: NKClientIdentityStore) -> Bool {
        generationLock.lock()
        defer { generationLock.unlock() }

        return lock.perform {
            guard storage == nil else { return false }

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
