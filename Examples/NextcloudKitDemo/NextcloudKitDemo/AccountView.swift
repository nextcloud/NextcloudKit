// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Marino Faggiana
// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI

///
/// The content shown once logged in: the user's files and information about the server.
///
struct AccountView: View {
    let account: DemoAccount

    var body: some View {
        TabView {
            NavigationStack {
                FolderView(account: account, serverUrl: account.homeServerUrl, title: "Files")
            }
            .tabItem {
                Label("Files", systemImage: "folder")
            }

            NavigationStack {
                ServerInfoView(account: account)
            }
            .tabItem {
                Label("Server", systemImage: "server.rack")
            }
        }
    }
}
