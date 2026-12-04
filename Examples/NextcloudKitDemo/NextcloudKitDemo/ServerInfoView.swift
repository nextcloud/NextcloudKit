// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Marino Faggiana
// SPDX-License-Identifier: GPL-3.0-or-later

import NextcloudKit
import SwiftUI

///
/// Shows what the server reports about itself and lets the user log out.
///
/// APIs shown here:
/// - `getServerStatusAsync` reads `status.php`, which needs no login.
/// - `getCapabilitiesAsync` reads the features the server supports for this account. Check them
///   before using an optional feature. NextcloudKit also caches them per account in `NKCapabilities.shared`.
///
struct ServerInfoView: View {
    let account: DemoAccount

    @Environment(DemoSession.self) private var session

    @State private var serverInfo: NextcloudKit.ServerInfo?
    @State private var capabilities: NKCapabilities.Capabilities?
    @State private var errorMessage: String?
    @State private var isLoggingOut = false

    var body: some View {
        Form {
            Section("Account") {
                LabeledContent("Name", value: account.displayName)
                LabeledContent("User ID", value: account.userId)
                LabeledContent("Server", value: account.urlBase)
            }

            if let serverInfo {
                Section("Status") {
                    LabeledContent("Product", value: serverInfo.productName)
                    LabeledContent("Version", value: serverInfo.version)
                    LabeledContent("Maintenance", value: serverInfo.maintenance ? "Yes" : "No")
                }
            }

            if let capabilities {
                Section("Capabilities") {
                    capabilityRow("Sharing", capabilities.fileSharingApiEnabled)
                    capabilityRow("Trash bin", capabilities.filesUndelete)
                    capabilityRow("Comments", capabilities.filesComments)
                    capabilityRow("User status", capabilities.userStatusEnabled)
                    capabilityRow("End-to-end encryption", capabilities.e2EEEnabled)
                    capabilityRow("Assistant", capabilities.assistantEnabled)
                }
            }

            Section {
                Button("Log Out", role: .destructive) {
                    isLoggingOut = true
                    Task { await session.logOut() }
                }
                .disabled(isLoggingOut)
            }
        }
        .navigationTitle("Server")
        .errorAlert(message: $errorMessage)
        .task { await load() }
        .refreshable { await load() }
    }

    private func capabilityRow(_ title: String, _ isEnabled: Bool) -> some View {
        LabeledContent(title) {
            Image(systemName: isEnabled ? "checkmark.circle.fill" : "xmark.circle")
                .foregroundStyle(isEnabled ? .green : .secondary)
        }
    }

    // MARK: - NextcloudKit calls

    private func load() async {
        let status = await NextcloudKit.shared.getServerStatusAsync(serverUrl: account.urlBase)

        switch status.result {
        case .success(let info):
            serverInfo = info
        case .failure(let error):
            errorMessage = DemoError(error: error).errorDescription
        }

        let result = await NextcloudKit.shared.getCapabilitiesAsync(account: account.account)

        guard result.error == .success else {
            errorMessage = DemoError(error: result.error).errorDescription
            return
        }

        capabilities = result.capabilities
    }
}
