// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

public extension NextcloudKit {
    ///
    /// Starts new connections and TLS handshakes for the account, or for every account when `nil`, e.g. after its client certificate changed.
    ///
    /// The Alamofire sessions are replaced; background sessions can't be and stay. Running requests finish on the previous sessions,
    /// so cancelling by listing a session's tasks only finds requests started after the reset.
    ///
    func resetSessions(account: String? = nil) {
        let accounts = account.map { [$0] } ?? nkCommonInstance.nksessions.all.map(\.account)
        let nkCommonInstance = nkCommonInstance

        for account in accounts {
            nkCommonInstance.nksessions.update(account: account) { session in
                NKRetiringSessions.shared.retire(session.sessionData)
                NKRetiringSessions.shared.retire(session.sessionDataNoCache)

                return NKSession(resetting: session, nkCommonInstance: nkCommonInstance)
            }
        }
    }
}

#if os(iOS) || os(visionOS)

public extension NextcloudKit {
    ///
    /// Binds an imported identity to the account and starts new connections, so the server sees the certificate right away.
    ///
    func bindClientIdentity(_ fingerprint: String, account: String, serverURL: URL, store: NKClientIdentityStore) throws(NKClientIdentityError) {
        try store.bind(fingerprint, account: account, serverURL: serverURL)

        resetSessions(account: account)
        resetUnauthorizedSession()
    }

    ///
    /// Sets up NextcloudKit like ``setup(groupIdentifier:delegate:memoryCapacity:diskCapacity:removeAllCachedResponses:)``
    /// and lets the store answer the client certificate challenges of all sessions. Other challenges still go to the delegate.
    ///
    /// A `nil` store keeps one set earlier. Sessions start over when another process changes the store's identities.
    ///
    func setup(groupIdentifier: String? = nil,
               delegate: NextcloudKitDelegate? = nil,
               memoryCapacity: Int = 30,
               diskCapacity: Int = 500,
               removeAllCachedResponses: Bool = false,
               clientIdentityStore: NKClientIdentityStore?) {
        setup(groupIdentifier: groupIdentifier, delegate: delegate, memoryCapacity: memoryCapacity, diskCapacity: diskCapacity, removeAllCachedResponses: removeAllCachedResponses)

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
        guard nkCommonInstance.clientIdentityStoreBox.updateGeneration() else { return }

        nkLog(info: "Client certificates changed, starting new connections")

        resetSessions()
        resetUnauthorizedSession()
    }
}

#endif
