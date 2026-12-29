// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import NextcloudKit
import UIKit

///
/// What an app tells the ``ClientCertificateBanner``, which shows client certificate problems and lets the user fix them.
///
/// Adopt it instead of `NKClientCertificateDelegate` and pass it as `clientCertificateDelegate` when setting up NextcloudKit. The banner finds it there.
///
@MainActor
public protocol ClientCertificateBannerDelegate: NKClientCertificateDelegate {
    ///
    /// The account a window shows, or `nil` without one. The banner appears in the windows on the failing account.
    ///
    func activeAccount(in windowScene: UIWindowScene) -> String?

    ///
    /// The name by which the user knows the account.
    ///
    func displayName(of account: String) -> String

    ///
    /// Shows another account in the window.
    ///
    func switchAccount(to account: String, in windowScene: UIWindowScene)

    ///
    /// Removes an account, which the user confirmed, and moves the windows on it to another account or the login.
    ///
    func removeAccount(_ account: String) async

    ///
    /// Whether the user can add an account, offered when there is no other one to switch to. `false` by default.
    ///
    var canAddAccount: Bool { get }

    ///
    /// Shows the login. Call `onClose` once it is gone, with or without a new account.
    ///
    func addAccount(in windowScene: UIWindowScene, onClose: @escaping @MainActor () -> Void)

    ///
    /// Asks the server again, every 15 seconds while the banner is up and after the user changed the certificate.
    /// By default, this checks the server status and removes the banner when that succeeds.
    ///
    /// Implement it to also load what failed meanwhile. Then call ``ClientCertificateBanner/dismiss(account:)`` once the server accepts the account.
    ///
    func checkServer(of account: String, in windowScene: UIWindowScene) async
}

public extension ClientCertificateBannerDelegate {
    func clientCertificateProblem(_ error: NKError, account: String) {
        ClientCertificateBanner.shared.show(error, account: account)
    }

    var canAddAccount: Bool { false }

    func addAccount(in windowScene: UIWindowScene, onClose: @escaping @MainActor () -> Void) {
        onClose()
    }

    func checkServer(of account: String, in windowScene: UIWindowScene) async {
        guard let serverURL = allAccounts().first(where: { $0.account == account })?.serverURL else { return }

        if case .success = await NextcloudKit.shared.getServerStatusAsync(serverUrl: serverURL.absoluteString, account: account).result {
            ClientCertificateBanner.shared.dismiss(account: account)
        }
    }
}
