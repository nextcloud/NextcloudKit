// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

#if os(iOS) || os(visionOS)

import Foundation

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
