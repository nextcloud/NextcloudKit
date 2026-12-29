// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

#if os(iOS) || os(visionOS)

import Foundation
import NextcloudKit

///
/// An app's side of client certificates, with a fixed list of accounts.
///
final class TestClientCertificateDelegate: NKClientCertificateDelegate {
    private let accounts: [(account: String, serverURL: URL)]

    init(accounts: [(account: String, serverURL: URL)] = []) {
        self.accounts = accounts
    }

    func allAccounts() -> [(account: String, serverURL: URL)] {
        accounts
    }
}

#endif
