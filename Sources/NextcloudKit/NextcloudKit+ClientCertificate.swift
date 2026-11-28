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
    /// Sets up NextcloudKit like ``setup(groupIdentifier:delegate:memoryCapacity:diskCapacity:removeAllCachedResponses:)``
    /// and lets the store answer the client certificate challenges of all sessions. Other challenges still go to the delegate.
    ///
    /// A `nil` store keeps one set earlier.
    ///
    func setup(groupIdentifier: String? = nil,
               delegate: NextcloudKitDelegate? = nil,
               memoryCapacity: Int = 30,
               diskCapacity: Int = 500,
               removeAllCachedResponses: Bool = false,
               clientIdentityStore: NKClientIdentityStore?) {
        setup(groupIdentifier: groupIdentifier, delegate: delegate, memoryCapacity: memoryCapacity, diskCapacity: diskCapacity, removeAllCachedResponses: removeAllCachedResponses)

        _ = nkCommonInstance.clientIdentityStoreBox.set(clientIdentityStore)
    }
}

#endif
