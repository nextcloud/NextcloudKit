// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Claudio Cambra
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import XCTest
@testable import NextcloudKit

final class ChunkedUploadIntegrationTests: BaseIntegrationXCTestCase {
    func test_chunkedReplacementChecksDestinationETag() async throws {
        let kit = try XCTUnwrap(ncKit)
        let account = UUID().uuidString
        let server = TestConstants.server
        let user = TestConstants.username
        let home = NKDav.homeURLStringNoSlash(urlBase: server, userId: user)
        let fileName = "chunked upload \(UUID().uuidString) %.txt"
        let destination = home + "/" + fileName
        let uploads = server + NKDav.basePath + "uploads/" + user + "/"
        let matchingFolder = UUID().uuidString
        let staleFolder = UUID().uuidString
        let options = NKRequestOptions(customHeader: ["Cache-Control": "no-cache"], timeout: 15)

        kit.appendSession(
            account: account,
            urlBase: server,
            user: user,
            userId: user,
            password: appToken,
            userAgent: "NextcloudKitIntegrationTests",
            groupIdentifier: ""
        )
        addTeardownBlock {
            for path in [destination, uploads + matchingFolder, uploads + staleFolder] {
                _ = await kit.deleteFileOrFolderAsync(serverUrlFileName: path, account: account, options: options)
            }
            kit.nkCommonInstance.nksessions.remove(account: account)
        }

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(account, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = directory.appendingPathComponent("source.txt")

        func readDestination() async throws -> (bytes: Data, etag: String) {
            let file = directory.appendingPathComponent(UUID().uuidString)
            let download = await kit.downloadAsync(
                serverUrlFileName: destination,
                fileNameLocalPath: file.path,
                account: account,
                options: options
            )
            XCTAssertEqual(download.nkError, .success)
            XCTAssertEqual(download.response?.response?.statusCode, 200)
            let etag = try XCTUnwrap(download.response?.response?.value(forHTTPHeaderField: "ETag"))
            return (try Data(contentsOf: file), etag)
        }

        func replaceDestination(with bytes: Data, etag: String, chunkFolder: String) async throws {
            try bytes.write(to: source)
            let staging = directory.appendingPathComponent(chunkFolder, isDirectory: true)
            try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: false)
            _ = try await kit.uploadChunkAsync(
                directory: directory.path,
                fileChunksOutputDirectory: staging.path,
                fileName: source.lastPathComponent,
                destinationFileName: fileName,
                date: nil,
                creationDate: nil,
                serverUrl: home,
                chunkFolder: chunkFolder,
                filesChunk: [],
                chunkSize: 8,
                account: account,
                options: options,
                ifMatch: etag
            )
        }

        let originalBytes = Data("original destination".utf8)
        try originalBytes.write(to: source)
        let upload = await kit.uploadAsync(
            serverUrlFileName: destination,
            fileNameLocalPath: source.path,
            account: account,
            options: options
        )
        XCTAssertEqual(upload.error, .success)
        let original = try await readDestination()
        XCTAssertEqual(original.bytes, originalBytes)

        // The server keeps the ETag of a file that is saved twice within the same second.
        try await Task.sleep(for: .seconds(1.1))

        let replacementBytes = Data("replacement from matching ETag".utf8)
        try await replaceDestination(with: replacementBytes, etag: original.etag, chunkFolder: matchingFolder)
        let replacement = try await readDestination()
        XCTAssertEqual(replacement.bytes, replacementBytes)
        XCTAssertNotEqual(replacement.etag, original.etag)

        do {
            try await replaceDestination(with: Data("stale replacement".utf8), etag: original.etag, chunkFolder: staleFolder)
            XCTFail("The final MOVE must reject the stale destination ETag")
        } catch let error as NKError {
            XCTAssertEqual(error.errorCode, 412)
        }

        let afterRejection = try await readDestination()
        XCTAssertEqual(afterRejection.bytes, replacementBytes)
        XCTAssertEqual(afterRejection.etag, replacement.etag)
    }
}
