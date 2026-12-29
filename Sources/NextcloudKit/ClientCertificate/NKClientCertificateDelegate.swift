// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

#if os(iOS) || os(visionOS)

import Foundation

///
/// What an app with client certificates tells NextcloudKit, which does the rest. Extensions need none.
///
/// Pass it to ``NextcloudKit/setup(groupIdentifier:delegate:memoryCapacity:diskCapacity:removeAllCachedResponses:clientIdentityStore:clientCertificateDelegate:)``.
///
public protocol NKClientCertificateDelegate: AnyObject, Sendable {
    ///
    /// Every account stored in the app, with or without a certificate, named as in `appendSession(account:…)`. Called on any thread.
    ///
    func allAccounts() -> [(account: String, serverURL: URL)]
}

#endif
