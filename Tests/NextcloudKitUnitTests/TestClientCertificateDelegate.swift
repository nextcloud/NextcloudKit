// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

#if os(iOS) || os(visionOS)

import Foundation
import NextcloudKit

///
/// An app's side of client certificates, with a fixed list of accounts, that records the problems it is told about.
///
final class TestClientCertificateDelegate: NKClientCertificateDelegate {
    private let accounts: [(account: String, serverURL: URL)]

    @MainActor private(set) var problems: [(error: NKError, account: String)] = []

    init(accounts: [(account: String, serverURL: URL)] = []) {
        self.accounts = accounts
    }

    func allAccounts() -> [(account: String, serverURL: URL)] {
        accounts
    }

    @MainActor func clientCertificateProblem(_ error: NKError, account: String) {
        problems.append((error, account))
    }
}

#endif
