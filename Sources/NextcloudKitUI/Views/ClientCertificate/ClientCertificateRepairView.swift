// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import NextcloudKit
import SwiftUI

///
/// Opened by the ``ClientCertificateBanner``: the import when the account has no certificate, otherwise its certificate page. Closes itself after an import.
///
struct ClientCertificateRepairView: View {
    let store: NKClientIdentityStore
    let account: String
    let serverURL: URL
    let reason: String
    let hasCertificate: Bool

    @Environment(\.dismiss) private var dismiss
    @State private var errorMessage: String?

    var body: some View {
        if hasCertificate {
            NavigationStack {
                ClientCertificateSettingsView(account: account, serverURL: serverURL, onImport: { dismiss() })
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button {
                                dismiss()
                            } label: {
                                Text("Done", bundle: .module, comment: "Button label which closes the client certificate page.")
                            }
                        }
                    }
            }
        } else {
            ClientCertificateImportView(store: store, serverURL: serverURL, reason: reason) { identity in
                do {
                    try store.bind(identity.fingerprint, account: account, serverURL: serverURL)
                    dismiss()
                } catch {
                    errorMessage = error.localizedDescription
                }
            }
            .alert(String(localized: "Client Certificate", bundle: .module, comment: "Title of the client certificate screens."), isPresented: Binding { errorMessage != nil } set: { if $0 == false { errorMessage = nil } }) {
                Button(role: .cancel) {} label: {
                    Text("OK", bundle: .module, comment: "Button label for error alert dismissal.")
                }
            } message: {
                Text(verbatim: errorMessage ?? "")
            }
        }
    }
}
