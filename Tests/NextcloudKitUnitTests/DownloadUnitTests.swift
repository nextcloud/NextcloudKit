// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Claudio Cambra
// SPDX-License-Identifier: GPL-3.0-or-later

import Alamofire
import Foundation
import Mocker
import Testing
@testable import NextcloudKit

struct DownloadUnitTests {
    @Test(arguments: [true, false])
    func successfulDownloadSavesContentsAndReturnsDestination(replaceExisting: Bool) async throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let parent = directory.appendingPathComponent("files", isDirectory: true)
        let destination = parent.appendingPathComponent("report.txt")
        if replaceExisting {
            try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: false)
            try Data("old contents".utf8).write(to: destination)
        }
        let newContents = Data("new contents".utf8)

        let result = try await download(to: destination, data: newContents)

        #expect(result.error == .success)
        #expect(result.response?.fileURL == destination)
        #expect(result.response?.value == destination)
        #expect(result.response?.response?.value(forHTTPHeaderField: "ETag") == "\"test-etag\"")
        #expect(try Data(contentsOf: destination) == newContents)
        #expect(try FileManager.default.contentsOfDirectory(atPath: parent.path) == [destination.lastPathComponent])
    }

    @Test(arguments: [true, false])
    func failedDownloadPreservesExistingFile(connectionFailure: Bool) async throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let destination = directory.appendingPathComponent("report.txt")
        let original = Data("old contents".utf8)
        try original.write(to: destination)

        let result = try await download(
            to: destination,
            status: 403,
            data: Data("server error".utf8),
            networkError: connectionFailure ? URLError(.notConnectedToInternet) : nil
        )

        #expect(result.error.errorCode == (connectionFailure ? NSURLErrorNotConnectedToInternet : 403))
        #expect(result.response?.fileURL == nil)
        #expect(try Data(contentsOf: destination) == original)
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path) == [destination.lastPathComponent])
    }

    @Test
    func successfulHTTPResponseReportsLocalInstallFailure() async throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let destination = directory.appendingPathComponent("report.txt", isDirectory: true)
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: false)
        let sentinel = destination.appendingPathComponent("existing.txt")
        let original = Data("keep this file".utf8)
        try original.write(to: sentinel)

        let result = try await download(to: destination, data: Data("new contents".utf8))

        #expect(result.response?.response?.statusCode == 200)
        #expect(result.error.errorCode != NKError.success.errorCode)
        #expect(result.response?.error?.isDownloadedFileMoveError == true)
        #expect(result.response?.fileURL == nil)
        #expect(try Data(contentsOf: sentinel) == original)
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path) == [destination.lastPathComponent])
    }

    @Test
    func successfulHTTPResponseReportsLocalStagingFailure() async throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let parent = directory.appendingPathComponent("files")
        let original = Data("a file where the destination needs a directory".utf8)
        try original.write(to: parent)
        let destination = parent.appendingPathComponent("report.txt")

        let result = try await download(to: destination, data: Data("new contents".utf8))

        #expect(result.response?.response?.statusCode == 200)
        #expect(result.error.errorCode != NKError.success.errorCode)
        #expect(result.response?.error?.isDownloadedFileMoveError == true)
        #expect(result.response?.fileURL == nil)
        #expect(try Data(contentsOf: parent) == original)
    }

    private func download(
        to destination: URL,
        status: Int = 200,
        data: Data,
        networkError: URLError? = nil
    ) async throws -> (response: AFDownloadResponse<URL?>?, error: NKError) {
        let account = UUID().uuidString
        let origin = "https://download-\(account.lowercased()).invalid"
        let url = try #require(URL(string: origin + "/report.txt"))
        Mock(
            url: url,
            statusCode: status,
            data: [.get: data],
            additionalHeaders: ["ETag": "\"test-etag\""],
            requestError: networkError
        ).register()

        let kit = NextcloudKit()
        let configuration = URLSessionConfiguration.af.default
        configuration.protocolClasses = [MockingURLProtocol.self]
        let session = NKSession(
            nkCommonInstance: kit.nkCommonInstance,
            urlBase: origin,
            user: "user",
            userId: "user",
            password: "password",
            account: account,
            userAgent: "NextcloudKit unit test",
            groupIdentifier: "",
            httpMaximumConnectionsPerHost: 1,
            httpMaximumConnectionsPerHostInDownload: 1,
            httpMaximumConnectionsPerHostInUpload: 1,
            sessionDataOverride: Session(configuration: configuration)
        )
        kit.nkCommonInstance.nksessions.append(session)

        let result = await kit.downloadAsync(
            serverUrlFileName: url,
            fileNameLocalPath: destination.path,
            account: account
        )
        return (result.response, result.nkError)
    }

    private func makeTemporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        return directory
    }
}
