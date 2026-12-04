// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Marino Faggiana
// SPDX-License-Identifier: GPL-3.0-or-later

import NextcloudKit
import QuickLook
import SwiftUI

///
/// Shows the details of a file and downloads it for preview.
///
/// API shown here: `downloadAsync` downloads a file to a local path and reports progress.
/// On servers with unified sharing, it also opens the sharing screen of NextcloudKitUI (``ShareView``).
///
struct FileView: View {
    let account: DemoAccount
    let file: NKFile

    /// The full WebDAV address of the file.
    let serverUrlFileName: String

    @State private var progress: Double?
    @State private var previewURL: URL?
    @State private var errorMessage: String?

    var body: some View {
        Form {
            Section("Details") {
                LabeledContent("Size", value: file.size.formatted(.byteCount(style: .file)))
                LabeledContent("Modified", value: file.date.formatted(date: .abbreviated, time: .shortened))
                LabeledContent("Type", value: file.contentType)
                LabeledContent("File ID", value: file.fileId)
            }

            Section {
                if let progress {
                    ProgressView(value: progress)
                } else {
                    Button("Download and Preview", systemImage: "arrow.down.circle") {
                        Task { await download() }
                    }
                }
            }

            if account.isUnifiedSharingEnabled {
                Section {
                    NavigationLink {
                        ShareView(account: account, file: file)
                    } label: {
                        Label("Sharing", systemImage: "person.2")
                    }
                }
            }
        }
        .navigationTitle(file.fileName)
        .navigationBarTitleDisplayMode(.inline)
        .quickLookPreview($previewURL)
        .errorAlert(message: $errorMessage)
    }

    // MARK: - NextcloudKit calls

    private func download() async {
        // Keep downloads apart per file id, since names repeat across folders.
        let folderURL = URL.cachesDirectory.appending(path: file.ocId, directoryHint: .isDirectory)
        let localURL = folderURL.appending(path: file.fileName)

        do {
            try FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
        } catch {
            errorMessage = error.localizedDescription
            return
        }

        progress = 0
        defer { progress = nil }

        let result = await NextcloudKit.shared.downloadAsync(serverUrlFileName: serverUrlFileName,
                                                             fileNameLocalPath: localURL.path(percentEncoded: false),
                                                             account: account.account,
                                                             progressHandler: { progress in
            let fractionCompleted = progress.fractionCompleted

            Task { @MainActor in
                // Ignore updates arriving after the download finished.
                if self.progress != nil {
                    self.progress = fractionCompleted
                }
            }
        })

        guard result.nkError == .success else {
            errorMessage = DemoError(error: result.nkError).errorDescription
            return
        }

        previewURL = localURL
    }
}
