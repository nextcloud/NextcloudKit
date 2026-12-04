// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Marino Faggiana
// SPDX-License-Identifier: GPL-3.0-or-later

import NextcloudKitUI
import SwiftUI

///
/// Shows the login until an account exists, then the account's content.
///
struct RootView: View {
    @Environment(DemoSession.self) private var session

    /// The Nextcloud blue. `ServerAddressView` derives a readable text color from it.
    @State private var backgroundColor = Color(red: 0, green: 0.51, blue: 0.79)

    var body: some View {
        if let account = session.current {
            AccountView(account: account)
        } else {
            // The whole Login Flow v2 comes from NextcloudKitUI: server address check, login in the
            // browser, polling for the app password and QR code login. The app only stores the result.
            ServerAddressView(backgroundColor: $backgroundColor,
                              brandImage: Image(systemName: "cloud.fill"),
                              sharedAccounts: [],
                              userAgent: DemoSession.userAgent) { host, name, password in
                try await session.addAccount(host: host, name: name, password: password)
            }
        }
    }
}
