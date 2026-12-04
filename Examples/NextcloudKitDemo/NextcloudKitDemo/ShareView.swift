// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Marino Faggiana
// SPDX-License-Identifier: GPL-3.0-or-later

import NextcloudKit
import NextcloudKitUI
import SwiftUI

///
/// The sharing screen of NextcloudKitUI for one file or folder.
///
/// `UnifiedShareListView` lists the shares of the file and opens its own editor to create or change
/// them. It calls the unified sharing APIs (`listUnifiedShares`, `createUnifiedShare`, ...) itself:
/// the app only passes the account and the file id. The screen needs a server with unified sharing,
/// which ``DemoAccount/isUnifiedSharingEnabled`` reports.
///
struct ShareView: View {
    let account: DemoAccount
    let file: NKFile

    /// Opens the editor for a new share when set, here from the toolbar button.
    @State private var createTrigger = CreateUnifiedShareTrigger()

    @State private var errorMessage: String?

    var body: some View {
        UnifiedShareListView(account: account.account,
                             sourceId: file.fileId,
                             internalLink: account.urlBase + "/index.php/f/" + file.fileId,
                             isDirectory: file.directory,
                             createTrigger: createTrigger) { error in
            errorMessage = DemoError(error: error).errorDescription
        }
        .navigationTitle("Sharing")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("New Share", systemImage: "plus") {
                    createTrigger.isPresenting = true
                }
            }
        }
        .errorAlert(message: $errorMessage)
    }
}
