// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import NextcloudKit
import SwiftUI

///
/// Shows the client certificate of an account and lets the user import, replace or remove it.
///
/// Changes start new connections for the account. Push it onto a navigation stack.
///
public struct ClientCertificateSettingsView: View {
    let store: NKClientIdentityStore
    let account: String
    let serverURL: URL
    let onRemove: (() -> Void)?

    @State private var identity: NKClientIdentity?
    @State private var isPresentingImport = false
    @State private var isConfirmingRemoval = false
    @State private var errorMessage: String?

    ///
    /// - Parameters:
    ///   - store: Where the account's certificate is stored.
    ///   - account: The account whose certificate is shown.
    ///   - serverURL: The account's server, whose host and port receive the certificate.
    ///   - onRemove: Runs after the user removed the certificate.
    ///
    public init(store: NKClientIdentityStore, account: String, serverURL: URL, onRemove: (() -> Void)? = nil) {
        self.store = store
        self.account = account
        self.serverURL = serverURL
        self.onRemove = onRemove
    }

    public var body: some View {
        Form {
            if let identity, identity.isMissing {
                Section {
                    Label {
                        Text("The certificate of this account is missing on this device, e.g. after restoring a backup. Import it again.", bundle: .module, comment: "Explanation for a client certificate that is bound to an account but gone from the keychain.")
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    }

                    importButton(String(localized: "Import Certificate…", bundle: .module, comment: "Button label which imports a client certificate."))
                }
            } else if let identity {
                Section {
                    ClientCertificateSummary(identity: identity)
                } footer: {
                    if let host = serverURL.host {
                        Text("Only \(host) receives this certificate.", bundle: .module, comment: "Explanation that a client certificate is presented only to one server. The placeholder is the server's host name.")
                    }
                }

                Section {
                    importButton(String(localized: "Replace Certificate…", bundle: .module, comment: "Button label which imports a client certificate in place of the current one."))

                    Button(role: .destructive) {
                        isConfirmingRemoval = true
                    } label: {
                        Text("Remove Certificate", bundle: .module, comment: "Button label which removes the client certificate of an account.")
                    }
                    .accessibilityIdentifier("removeClientCertificate")
                    // Anchored to the button, so the dialog grows from it.
                    .confirmationDialog(String(localized: "Remove the certificate? The server may refuse this account without it.", bundle: .module, comment: "Confirmation question before removing the client certificate of an account."), isPresented: $isConfirmingRemoval, titleVisibility: .visible) {
                        Button(role: .destructive) {
                            remove()
                        } label: {
                            Text("Remove Certificate", bundle: .module, comment: "Button label which removes the client certificate of an account.")
                        }
                    }
                }
            } else {
                Section {
                    importButton(String(localized: "Import Certificate…", bundle: .module, comment: "Button label which imports a client certificate."))
                } footer: {
                    Text("Some servers require a certificate in addition to the password. Your administrator provides it as a file.", bundle: .module, comment: "Explanation of client certificates when an account has none.")
                }
            }
        }
        .navigationTitle(String(localized: "Client Certificate", bundle: .module, comment: "Title of the client certificate screens."))
        .onAppear(perform: reload)
        .sheet(isPresented: $isPresentingImport) {
            ClientCertificateImportView(store: store, serverURL: serverURL) { imported in
                isPresentingImport = false
                bind(imported)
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

    private func importButton(_ title: String) -> some View {
        Button {
            isPresentingImport = true
        } label: {
            Text(verbatim: title)
        }
        .accessibilityIdentifier("importClientCertificate")
    }

    private func reload() {
        identity = store.identity(forAccount: account)
    }

    private func bind(_ imported: NKClientIdentity) {
        do {
            try store.bind(imported.fingerprint, account: account, serverURL: serverURL)
        } catch {
            errorMessage = error.localizedDescription
        }

        didChange()
    }

    private func remove() {
        do {
            try store.unbind(account: account, deleteIdentity: true)
        } catch {
            errorMessage = error.localizedDescription
        }

        didChange()

        if errorMessage == nil {
            onRemove?()
        }
    }

    private func didChange() {
        NextcloudKit.shared.resetSessions(account: account)
        NextcloudKit.shared.resetUnauthorizedSession()
        reload()
    }
}
