// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import NextcloudKit
import NextcloudKitUI
import UIKit

///
/// The app's side of client certificates, for servers that ask for one (mTLS).
///
/// NextcloudKit asks for the accounts here and does the rest: the import during the login, sending the
/// certificate, and the banner when one is missing or refused. The remaining steps are one call each:
///
/// 1. Pass this delegate to the setup (``NextcloudKitDemoApp``).
/// 2. Keep the certificate of the login (``DemoSession/addAccount(host:name:password:context:)``).
/// 3. Report a removed account (``DemoSession/logOut()``).
/// 4. Check the server when the app comes back (``AccountView``).
/// 5. Show the certificate in the settings, and pause the banner meanwhile (``ServerInfoView``).
/// 6. Leave certificate errors of other requests to the banner (``DemoAccount/report(_:)``).
///
final class DemoCertificateDelegate: ClientCertificateBannerDelegate {
    private let session: DemoSession

    init(session: DemoSession) {
        self.session = session
    }

    /// A real app reads its database. The demo stores no accounts, so its sessions are all it has.
    nonisolated func allAccounts() -> [(account: String, serverURL: URL)] {
        NextcloudKit.shared.nkCommonInstance.nksessions.all.compactMap { session in
            URL(string: session.urlBase).map { (session.account, $0) }
        }
    }

    func activeAccount(in windowScene: UIWindowScene) -> String? {
        session.current?.account
    }

    func displayName(of account: String) -> String {
        session.current?.displayName ?? account
    }

    func switchAccount(to account: String, in windowScene: UIWindowScene) {
        // Never called, as the demo has one account at a time.
    }

    func removeAccount(_ account: String) async {
        await session.logOut()
    }
}

extension DemoAccount {
    ///
    /// Shows the banner for a client certificate error of one of the account's requests.
    ///
    /// - Returns: The message to show for any other error, or `nil` when the banner explains it.
    ///
    @MainActor
    func report(_ error: NKError) -> String? {
        guard error.isClientCertificateError else {
            return DemoError(error: error).errorDescription
        }

        ClientCertificateBanner.shared.show(error, account: account)

        return nil
    }
}
