// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Marino Faggiana
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import NextcloudKit
import NextcloudKitUI

///
/// Holds the logged-in account and registers it with NextcloudKit.
///
/// A real app stores the app password in the Keychain and calls `appendSession` again for every
/// saved account at launch. The demo keeps the account in memory only, so you log in on each launch.
///
@MainActor
@Observable
final class DemoSession {
    /// The user agent sent with every request. Servers show it in the list of connected devices.
    static let userAgent = "Mozilla/5.0 (iOS) NextcloudKitDemo/1.0"

    /// The logged-in account, or `nil` while the login view is shown.
    private(set) var current: DemoAccount?

    ///
    /// Called by `ServerAddressView` once the Login Flow v2 has produced an app password.
    ///
    /// This is the `AddAccountContextHandler` of NextcloudKitUI: the view stays busy until it returns
    /// and shows the error it throws.
    ///
    func addAccount(host: URL, name: String, password: String, context: AddAccountContext) async throws {
        var urlBase = host.absoluteString

        while urlBase.hasSuffix("/") {
            urlBase.removeLast()
        }

        let account = "\(name) \(urlBase)"

        // Keep the client certificate the login used, if the server asked for one. This comes before the account's
        // first request, which would present the old certificate if the account was logged in before.
        try context.bindClientCertificate(to: account)

        // 1. Register a session for the account. From now on, every API finds the server address
        //    and credentials through `account:`. The user id is not known yet, so start with the login name.
        NextcloudKit.shared.appendSession(account: account,
                                          urlBase: urlBase,
                                          user: name,
                                          userId: name,
                                          password: password,
                                          userAgent: Self.userAgent,
                                          groupIdentifier: "")

        // 2. Ask the server who we are. This also checks that the credentials work.
        let result = await NextcloudKit.shared.getUserProfileAsync(account: account)

        guard result.error == .success, let profile = result.userProfile else {
            NextcloudKit.shared.nkCommonInstance.nksessions.remove(account: account)
            NextcloudKit.shared.accountRemoved(account, identity: .keepForServer)

            // An `NKError`, so that the login can offer importing a client certificate and try again.
            throw result.error == .success ? NKError.invalidData : result.error
        }

        // 3. Store the real user id, which WebDAV addresses need.
        NextcloudKit.shared.updateSession(account: account, userId: profile.userId)

        // 4. Read what the server supports, to show only the features it has.
        let capabilities = await NextcloudKit.shared.getCapabilitiesAsync(account: account).capabilities

        current = DemoAccount(account: account,
                              urlBase: urlBase,
                              user: name,
                              userId: profile.userId,
                              displayName: profile.displayName.isEmpty ? name : profile.displayName,
                              isUnifiedSharingEnabled: capabilities?.unifiedSharingEnabled ?? false)
    }

    ///
    /// Revoke the app password on the server and forget the session locally.
    ///
    /// Revoking removes the demo from the user's connected devices in the server's security settings.
    ///
    func logOut() async {
        guard let current else {
            return
        }

        let account = current.account
        let sessions = NextcloudKit.shared.nkCommonInstance.nksessions

        if let session = sessions.session(forAccount: account) {
            // The result does not matter here: the account is removed locally either way.
            _ = await NextcloudKit.shared.deleteAppPasswordAsync(serverUrl: session.urlBase,
                                                                 username: session.user,
                                                                 password: session.password,
                                                                 userAgent: Self.userAgent,
                                                                 account: account)
        }

        sessions.remove(account: account)
        // Deletes the account's client certificate, unless another account uses it.
        NextcloudKit.shared.accountRemoved(account)
        await NKCapabilities.shared.removeCapabilities(for: account)
        self.current = nil
    }
}
