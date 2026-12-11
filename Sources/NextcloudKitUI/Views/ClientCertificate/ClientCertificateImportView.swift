// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import NextcloudKit
import SwiftUI
import UniformTypeIdentifiers

///
/// Imports a client certificate from a PKCS #12 file (`.p12`, `.pfx`) into a ``NKClientIdentityStore`` and shows what it contains.
///
/// Present it in a sheet. It dismisses itself when cancelled. The imported identity isn't bound to anything yet;
/// bind it in `onImport`, or it is removed after a day.
///
public struct ClientCertificateImportView: View {
    let store: NKClientIdentityStore
    let serverURL: URL?
    let reason: String?
    let onImport: @MainActor (NKClientIdentity) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var isPresentingFileImporter = false
    @State private var fileName: String?
    @State private var fileData: Data?
    @State private var password = ""
    @State private var isImporting = false
    @State private var errorMessage: String?
    @State private var identity: NKClientIdentity?
    @FocusState private var isPasswordFocused: Bool

    ///
    /// - Parameters:
    ///   - store: Stores the imported certificate.
    ///   - serverURL: The server the certificate is for, named in the explanation.
    ///   - reason: Why a certificate is needed, e.g. the server's refusal.
    ///   - onImport: Called with the imported certificate once the user confirmed it.
    ///
    public init(store: NKClientIdentityStore, serverURL: URL? = nil, reason: String? = nil, onImport: @escaping @MainActor (NKClientIdentity) -> Void) {
        self.store = store
        self.serverURL = serverURL
        self.reason = reason
        self.onImport = onImport
    }

    public var body: some View {
        NavigationStack {
            Form {
                if let reason {
                    Section {
                        Label {
                            Text(reason)
                        } icon: {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                        }
                    }
                }

                if let identity {
                    Section {
                        ClientCertificateSummary(identity: identity)
                    } footer: {
                        ClientCertificateScopeNote(serverURL: serverURL)
                    }
                } else {
                    fileSection

                    if fileData != nil {
                        passwordSection
                    }
                }
            }
            .navigationTitle(String(localized: "Client Certificate", bundle: .module, comment: "Title of the client certificate screens."))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Text("Cancel", bundle: .module, comment: "Button label")
                    }
                    .accessibilityIdentifier("cancelClientCertificateImport")
                }

                ToolbarItem(placement: .confirmationAction) {
                    confirmationButton
                }
            }
            .fileImporter(isPresented: $isPresentingFileImporter, allowedContentTypes: [.pkcs12]) { result in
                readFile(result)
            }
            .disabled(isImporting)
        }
        .interactiveDismissDisabled(isImporting)
    }

    private var fileSection: some View {
        Section {
            Button {
                isPresentingFileImporter = true
            } label: {
                Label {
                    Text(verbatim: fileName ?? String(localized: "Choose File…", bundle: .module, comment: "Button label which opens the file picker for a client certificate."))
                } icon: {
                    Image(systemName: "doc.badge.plus")
                }
            }
            .accessibilityIdentifier("chooseClientCertificateFile")
        } footer: {
            VStack(alignment: .leading, spacing: 8) {
                if let errorMessage {
                    Text(verbatim: errorMessage)
                        .foregroundStyle(.red)
                }

                Text("The .p12 or .pfx file from your administrator. You'll also need the file's password.", bundle: .module, comment: "Explanation of the file a client certificate is imported from.")

                ClientCertificateScopeNote(serverURL: serverURL)
            }
        }
    }

    private var passwordSection: some View {
        Section {
            SecureField(text: $password) {
                Text("Certificate Password", bundle: .module, comment: "Placeholder of the password field of a client certificate file.")
            }
            .focused($isPasswordFocused)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .privacySensitive()
            .submitLabel(.done)
            .onSubmit(importFile)
            .accessibilityIdentifier("clientCertificatePassword")
        }
    }

    @ViewBuilder
    private var confirmationButton: some View {
        if let identity {
            Button {
                onImport(identity)
            } label: {
                Text("Use", bundle: .module, comment: "Button label which confirms an imported client certificate.")
            }
            .accessibilityIdentifier("useClientCertificate")
        } else if isImporting {
            ProgressView()
        } else {
            Button {
                importFile()
            } label: {
                Text("Import", bundle: .module, comment: "Button label which imports a client certificate file.")
            }
            .disabled(fileData == nil)
            .accessibilityIdentifier("importClientCertificate")
        }
    }

    private func readFile(_ result: Result<URL, Error>) {
        errorMessage = nil

        switch result {
        case .success(let url):
            // Files outside the app's container can only be read within security-scoped access.
            let isAccessing = url.startAccessingSecurityScopedResource()

            defer {
                if isAccessing {
                    url.stopAccessingSecurityScopedResource()
                }
            }

            do {
                fileData = try Data(contentsOf: url)
                fileName = url.lastPathComponent
                isPasswordFocused = true
            } catch {
                nkLog(error: "Reading the client certificate file failed: \(error)")
                fileData = nil
                fileName = nil
                errorMessage = error.localizedDescription
            }
        case .failure(let error):
            nkLog(error: "Picking the client certificate file failed: \(error)")
        }
    }

    private func importFile() {
        guard let fileData, isImporting == false else { return }

        isImporting = true
        errorMessage = nil

        let store = store
        let enteredPassword = password

        Task {
            // Decrypting the file and writing to the keychain take a moment.
            let result = await Task.detached { () -> Result<NKClientIdentity, Error> in
                do {
                    return .success(try store.importPKCS12(fileData, password: enteredPassword))
                } catch {
                    return .failure(error)
                }
            }.value

            isImporting = false

            switch result {
            case .success(let imported):
                identity = imported
            case .failure(let error):
                nkLog(error: "Importing the client certificate failed: \(error)")
                errorMessage = error.localizedDescription

                if let error = error as? NKClientIdentityError, [.wrongPasswordOrUnsupportedFormat, .passwordRequired].contains(error) {
                    password = ""
                    isPasswordFocused = true
                }
            }
        }
    }
}
