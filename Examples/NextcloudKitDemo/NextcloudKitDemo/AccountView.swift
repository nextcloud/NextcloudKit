// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Marino Faggiana
// SPDX-License-Identifier: GPL-3.0-or-later

import NextcloudKit
import SwiftUI

///
/// The content shown once logged in: the user's files and information about the server.
///
struct AccountView: View {
    let account: DemoAccount

    @Environment(\.scenePhase) private var scenePhase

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
        .onChange(of: scenePhase) {
            guard scenePhase == .active else {
                return
            }

            // NextcloudKit reports a client certificate problem when this check fails, so repeat it whenever the app comes back.
            Task {
                _ = await NextcloudKit.shared.getServerStatusAsync(serverUrl: account.urlBase, account: account.account)
            }
        }
    }
}
