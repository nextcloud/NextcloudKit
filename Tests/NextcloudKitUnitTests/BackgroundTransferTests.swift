// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Claudio Cambra
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing
@testable import NextcloudKit

struct BackgroundTransferTests {
    @Test(arguments: [
        ("https://example.invalid/reports/2026/report", "report", "https://example.invalid/reports/2026"),
        ("https://example.invalid/report/2026/report", "report", "https://example.invalid/report/2026"),
        ("https://example.invalid/report", "report", "https://example.invalid"),
        ("https://[::1]:9443/team%20files/literal%2520/report%20%25.txt?download=1#fragment", "report %.txt", "https://[::1]:9443/team files/literal%20")
    ])
    func callbacksReportFileNameAndParentURL(location: (request: String, fileName: String, serverUrl: String)) async throws {
        let url = try #require(URL(string: location.request))
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }

        let downloadTask = session.downloadTask(with: url)
        var uploadRequest = URLRequest(url: url)
        uploadRequest.httpMethod = "PUT"
        let uploadTask = session.uploadTask(with: uploadRequest, from: Data())

        await confirmation("Background transfer callbacks", expectedCount: 4) { received in
            var common = NKCommon()
            common.delegate = BackgroundTransferDelegate { fileName, serverUrl in
                #expect(fileName == location.fileName)
                #expect(serverUrl == location.serverUrl)
                received()
            }
            let background = NKBackground(nkCommonInstance: common)

            background.urlSession(session, downloadTask: downloadTask, didWriteData: 1, totalBytesWritten: 1, totalBytesExpectedToWrite: 2)
            background.urlSession(session, task: uploadTask, didSendBodyData: 1, totalBytesSent: 1, totalBytesExpectedToSend: 2)
            background.urlSession(session, task: downloadTask, didCompleteWithError: nil)
            background.urlSession(session, task: uploadTask, didCompleteWithError: nil)
        }
    }

    @Test func uploadOfUnreadableFileReturnsAnError() throws {
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data("content".utf8).write(to: fileURL)
        // No read permission: the file exists, but opening it fails.
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: fileURL.path)
        defer { try? FileManager.default.removeItem(at: fileURL) }

        let (task, error) = NKBackground(nkCommonInstance: NKCommon()).upload(
            serverUrlFileName: "https://example.invalid/file.mov",
            fileNameLocalPath: fileURL.path,
            dateCreationFile: nil,
            dateModificationFile: nil,
            account: "account",
            sessionIdentifier: "session")

        #expect(task == nil)
        #expect(error != .success)
    }

    @Test func uploadOfDirectoryReturnsAnError() {
        let (task, error) = NKBackground(nkCommonInstance: NKCommon()).upload(
            serverUrlFileName: "https://example.invalid/file.mov",
            fileNameLocalPath: FileManager.default.temporaryDirectory.path,
            dateCreationFile: nil,
            dateModificationFile: nil,
            account: "account",
            sessionIdentifier: "session")

        #expect(task == nil)
        #expect(error == .urlError)
    }
}
