// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

#if os(iOS) || os(visionOS)

import Foundation

///
/// What an app with client certificates tells NextcloudKit, which does the rest. Extensions need none.
/// Apps with NextcloudKitUI adopt its `ClientCertificateBannerDelegate` instead, which also shows the problems.
///
/// Pass it to ``NextcloudKit/setup(groupIdentifier:delegate:memoryCapacity:diskCapacity:removeAllCachedResponses:clientIdentityStore:clientCertificateDelegate:)``.
///
public protocol NKClientCertificateDelegate: AnyObject, Sendable {
    ///
    /// Every account stored in the app, with or without a certificate, named as in `appendSession(account:…)`. Called on any thread, also from within `appendSession`.
    ///
    func allAccounts() -> [(account: String, serverURL: URL)]

    ///
    /// The account's server asks for a client certificate, refuses the one it got, or answers the server status check with a 403 that may be about one.
    ///
    /// Called for every failing check, so show one message at a time. When `error.isClientCertificateError` is false, a firewall may be the cause.
    ///
    @MainActor func clientCertificateProblem(_ error: NKError, account: String)
}

#endif
