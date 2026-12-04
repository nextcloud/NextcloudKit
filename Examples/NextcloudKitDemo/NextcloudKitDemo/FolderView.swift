// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Marino Faggiana
// SPDX-License-Identifier: GPL-3.0-or-later

import NextcloudKit
import SwiftUI

///
/// Lists a folder and lets the user create folders, upload a file and delete items.
///
/// APIs shown here:
/// - `readFileOrFolderAsync` lists a folder (WebDAV `PROPFIND`).
/// - `createFolderAsync` creates a folder (WebDAV `MKCOL`).
/// - `uploadAsync` uploads a local file (WebDAV `PUT`).
/// - `deleteFileOrFolderAsync` deletes an item, moving it to the trash bin (WebDAV `DELETE`).
///
/// All of them take the full WebDAV address of the item, built from ``DemoAccount/homeServerUrl``.
///
struct FolderView: View {
    let account: DemoAccount

    /// The WebDAV address of the folder, without trailing slash.
    let serverUrl: String

    let title: String

    @State private var files: [NKFile] = []
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var isPresentingNewFolder = false
    @State private var newFolderName = ""

    var body: some View {
        List {
            ForEach(files, id: \.ocId) { file in
                NavigationLink {
                    if file.directory {
                        FolderView(account: account, serverUrl: serverUrlFileName(of: file), title: file.fileName)
                    } else {
                        FileView(account: account, file: file, serverUrlFileName: serverUrlFileName(of: file))
                    }
                } label: {
                    FileRow(file: file)
                }
            }
            .onDelete { offsets in
                Task { await delete(at: offsets) }
            }
        }
        .overlay {
            if isLoading, files.isEmpty {
                ProgressView()
            } else if files.isEmpty {
                ContentUnavailableView("Empty Folder", systemImage: "folder")
            }
        }
        .navigationTitle(title)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button("New Folder", systemImage: "folder.badge.plus") {
                        newFolderName = ""
                        isPresentingNewFolder = true
                    }

                    Button("Upload Sample File", systemImage: "arrow.up.doc") {
                        Task { await uploadSampleFile() }
                    }
                } label: {
                    Label("Add", systemImage: "plus")
                }
            }
        }
        .alert("New Folder", isPresented: $isPresentingNewFolder) {
            TextField("Name", text: $newFolderName)
            Button("Cancel", role: .cancel) {}
            Button("Create") {
                Task { await createFolder(named: newFolderName) }
            }
        }
        .errorAlert(message: $errorMessage)
        .task { await load() }
        .refreshable { await load() }
    }

    /// The full WebDAV address of an item in this folder.
    private func serverUrlFileName(of file: NKFile) -> String {
        serverUrl + "/" + file.fileName
    }

    // MARK: - NextcloudKit calls

    private func load() async {
        isLoading = true
        defer { isLoading = false }

        // Depth "1" returns the folder itself followed by its direct children.
        let result = await NextcloudKit.shared.readFileOrFolderAsync(serverUrlFileName: serverUrl,
                                                                     depth: "1",
                                                                     account: account.account)

        guard result.error == .success, let readFiles = result.files else {
            errorMessage = DemoError(error: result.error).errorDescription
            return
        }

        // Leave out the folder itself. The user's root folder is reported with a placeholder name.
        let rootFileName = NextcloudKit.shared.nkCommonInstance.rootFileName

        files = readFiles
            .filter { $0.fileName != rootFileName && $0.serverUrl + "/" + $0.fileName != serverUrl }
            .sorted { lhs, rhs in
                if lhs.directory != rhs.directory {
                    return lhs.directory
                }

                return lhs.fileName.localizedStandardCompare(rhs.fileName) == .orderedAscending
            }
    }

    private func createFolder(named name: String) async {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)

        guard name.isEmpty == false else {
            return
        }

        let result = await NextcloudKit.shared.createFolderAsync(serverUrlFileName: serverUrl + "/" + name,
                                                                 account: account.account)

        guard result.error == .success else {
            errorMessage = DemoError(error: result.error).errorDescription
            return
        }

        await load()
    }

    private func uploadSampleFile() async {
        // Write a small text file to upload.
        let fileName = "NextcloudKit Demo \(Int(Date.now.timeIntervalSince1970)).txt"
        let localURL = URL.temporaryDirectory.appending(path: fileName)

        do {
            try Data("Uploaded with NextcloudKit.\n".utf8).write(to: localURL)
        } catch {
            errorMessage = error.localizedDescription
            return
        }

        defer { try? FileManager.default.removeItem(at: localURL) }

        // Files larger than the server's limit need `uploadChunkAsync` instead.
        let result = await NextcloudKit.shared.uploadAsync(serverUrlFileName: serverUrl + "/" + fileName,
                                                           fileNameLocalPath: localURL.path(percentEncoded: false),
                                                           account: account.account)

        guard result.error == .success else {
            errorMessage = DemoError(error: result.error).errorDescription
            return
        }

        await load()
    }

    private func delete(at offsets: IndexSet) async {
        for file in offsets.map({ files[$0] }) {
            let result = await NextcloudKit.shared.deleteFileOrFolderAsync(serverUrlFileName: serverUrlFileName(of: file),
                                                                           account: account.account)

            guard result.error == .success else {
                errorMessage = DemoError(error: result.error).errorDescription
                break
            }
        }

        await load()
    }
}
