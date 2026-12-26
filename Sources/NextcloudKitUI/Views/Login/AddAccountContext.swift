// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

///
/// Like ``AddAccountHandler``, with what else the login knows about the new account.
///
public typealias AddAccountContextHandler = @MainActor (_ host: URL, _ name: String, _ password: String, _ context: AddAccountContext) async throws -> Void

///
/// What the login knows about a new account besides its credentials.
///
public struct AddAccountContext: Sendable {
    ///
    /// The client certificate the login presented to the server, if any.
    /// Bind it to the new account with `NKClientIdentityStore.bind(_:account:serverURL:)` once the account exists.
    ///
    public let clientIdentityFingerprint: String?

    public init(clientIdentityFingerprint: String? = nil) {
        self.clientIdentityFingerprint = clientIdentityFingerprint
    }
}
