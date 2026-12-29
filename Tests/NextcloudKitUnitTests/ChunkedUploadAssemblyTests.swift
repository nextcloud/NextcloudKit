// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest
import Alamofire
@testable import NextcloudKit

/// Unit tests for chunk-assembly MOVE failures and deriving the assembled file from response headers.
final class ChunkedUploadAssemblyTests: XCTestCase {
    private func makeKit() -> NextcloudKit {
        #if swift(<6.0)
        return NextcloudKit.shared
        #else
        return NextcloudKit()
        #endif
    }

    private func uploadThroughMockedAssembly(
        moveStatus: Int,
        overwrite: Bool = true,
        host: String? = nil,
        cancelAfterChunk: Bool = false,
        options: NKRequestOptions = .init(),
        ifMatch: String? = nil,
        destinationFileName: String? = nil,
        assemblyChecksum: @escaping () throws -> String? = { nil },
        assembling: @escaping () -> Void = { }
    ) async throws -> (error: NKError?, file: NKFile?) {
        let kit = makeKit()
        let account = UUID().uuidString
        let urlBase = "https://\(host ?? "assembly-\(moveStatus).test")"
        let configuration = URLSessionConfiguration.af.default
        configuration.protocolClasses = [ChunkedUploadURLProtocol.self]
        let session = NKSession(nkCommonInstance: kit.nkCommonInstance,
                                urlBase: urlBase,
                                user: "user",
                                userId: "user",
                                password: "password",
                                account: account,
                                userAgent: "NextcloudKitTests",
                                groupIdentifier: "",
                                httpMaximumConnectionsPerHost: 1,
                                httpMaximumConnectionsPerHostInDownload: 1,
                                httpMaximumConnectionsPerHostInUpload: 1,
                                sessionDataOverride: Alamofire.Session(configuration: configuration))
        kit.nkCommonInstance.nksessions.append(session)
        defer { kit.nkCommonInstance.nksessions.remove(account: account) }

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try Data("chunk".utf8).write(to: directory.appendingPathComponent("source.txt"))
        try Data("chunk".utf8).write(to: directory.appendingPathComponent("00001"))

        do {
            let result = try await kit.uploadChunkAsync(
                directory: directory.path,
                fileName: "source.txt",
                destinationFileName: destinationFileName,
                date: nil,
                creationDate: nil,
                serverUrl: urlBase + "/remote.php/dav/files/user",
                chunkFolder: "chunks",
                filesChunk: [(fileName: "00001", size: 5)],
                chunkSize: 5,
                assemblyChecksum: assemblyChecksum,
                account: account,
                options: options,
                ifMatch: ifMatch,
                overwrite: overwrite,
                uploaded: { _ in
                    if cancelAfterChunk {
                        withUnsafeCurrentTask { $0?.cancel() }
                    }
                },
                assembling: assembling
            )
            return (nil, result.file)
        } catch let error as NKError {
            return (error, nil)
        }
    }

    private func cancelledAssembly(moveStatus: Int, headersPresent: Bool = true, cancelDuringReadback: Bool = false) async throws -> (error: NKError?, file: NKFile?) {
        let host = "assembly-\(UUID().uuidString)-\(moveStatus).test"
        let (requests, continuation) = AsyncStream<ChunkedUploadURLProtocol>.makeStream()
        defer {
            continuation.finish()
            ChunkedUploadURLProtocol.setHandler(forHost: host, handler: nil)
        }
        let readback = Data("""
        <?xml version="1.0"?>
        <d:multistatus xmlns:d="DAV:" xmlns:oc="http://owncloud.org/ns">
          <d:response><d:href>/remote.php/dav/files/user/source.txt</d:href>
            <d:propstat><d:prop><d:resourcetype/><d:getcontentlength>5</d:getcontentlength>
              <d:getetag>"assembled-etag"</d:getetag><oc:id>assembled-file-id</oc:id>
            </d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat>
          </d:response>
        </d:multistatus>
        """.utf8)
        ChunkedUploadURLProtocol.setHandler(forHost: host) { request in
            if request.request.httpMethod == "MOVE" {
                if cancelDuringReadback {
                    request.respond(status: moveStatus)
                } else {
                    continuation.yield(request)
                }
                return true
            }
            if request.request.httpMethod == "PROPFIND", request.request.url?.path.hasSuffix("/source.txt") == true {
                if cancelDuringReadback {
                    continuation.yield(request)
                } else {
                    request.respond(status: 207, data: readback)
                }
                return true
            }
            return false
        }
        let task = Task { try await uploadThroughMockedAssembly(moveStatus: moveStatus, host: host) }
        defer { task.cancel() }
        var iterator = requests.makeAsyncIterator()
        let nextRequest = await iterator.next()
        let pending = try XCTUnwrap(nextRequest)
        task.cancel()
        if cancelDuringReadback {
            pending.respond(status: 207, data: readback)
        } else {
            pending.respond(status: moveStatus, headers: headersPresent ? ["OC-FileID": "assembled-file-id", "OC-ETag": "assembled-etag"] : [:])
        }
        return try await task.value
    }

    func test_cancellationDuringSuccessfulAssemblyPreservesFileIdentity() async throws {
        let result = try await cancelledAssembly(moveStatus: 201)
        XCTAssertNil(result.error)
        XCTAssertEqual(result.file?.ocId, "assembled-file-id")
        XCTAssertEqual(result.file?.etag, "assembled-etag")
    }

    func test_cancellationDuringSuccessfulAssemblyStillReadsMissingIdentity() async throws {
        let result = try await cancelledAssembly(moveStatus: 201, headersPresent: false)
        XCTAssertNil(result.error)
        XCTAssertEqual(result.file?.ocId, "assembled-file-id")
    }

    func test_cancellationDuringAssemblyReadbackPreservesFileIdentity() async throws {
        let result = try await cancelledAssembly(moveStatus: 201, headersPresent: false, cancelDuringReadback: true)
        XCTAssertNil(result.error)
        XCTAssertEqual(result.file?.ocId, "assembled-file-id")
    }

    func test_cancellationDuringFailedAssemblyPreservesServerError() async throws {
        let result = try await cancelledAssembly(moveStatus: 507)
        XCTAssertEqual(result.error?.errorCode, 507)
        XCTAssertNil(result.file)
    }

    func test_cancellationBeforeAssemblyStopsUpload() async throws {
        do {
            _ = try await uploadThroughMockedAssembly(moveStatus: 201, cancelAfterChunk: true)
            XCTFail("Cancellation before assembly should stop the upload")
        } catch is CancellationError {
            // No remote file has been committed yet.
        }
    }

    func test_failedAssemblyMove_throwsServerError() async throws {
        let result = try await uploadThroughMockedAssembly(moveStatus: 507)
        XCTAssertEqual(result.error?.errorCode, 507)
    }

    func test_assemblyMove_withoutOverwriteThrowsCollisionError() async throws {
        let result = try await uploadThroughMockedAssembly(moveStatus: 412, overwrite: false)
        XCTAssertEqual(result.error?.errorCode, 412)
        XCTAssertNil(result.file)
    }

    func test_assemblyMove_withOverwriteReplacesExistingDestination() async throws {
        let result = try await uploadThroughMockedAssembly(moveStatus: 412)
        XCTAssertNil(result.error)
        XCTAssertEqual(result.file?.ocId, "assembled-file-id")
    }

    func test_successfulAssemblyMove_returnsFile() async throws {
        let result = try await uploadThroughMockedAssembly(moveStatus: 201)
        XCTAssertNil(result.error)
        XCTAssertEqual(result.file?.ocId, "assembled-file-id")
    }

    func test_successfulAssemblyMove_fallsBackToETagWhenOCETagIsEmpty() async throws {
        for ocETag in ["", "\"\""] {
            let host = "assembly-\(UUID().uuidString.lowercased())-201.test"
            ChunkedUploadURLProtocol.setHandler(forHost: host) { request in
                guard request.request.httpMethod == "MOVE" else { return false }
                request.respond(
                    status: 201,
                    headers: [
                        "OC-FileID": "assembled-file-id",
                        "OC-ETag": ocETag,
                        "ETag": "\"standard-etag\""
                    ]
                )
                return true
            }
            defer { ChunkedUploadURLProtocol.setHandler(forHost: host, handler: nil) }

            let result = try await uploadThroughMockedAssembly(moveStatus: 201, host: host)

            XCTAssertNil(result.error)
            XCTAssertEqual(result.file?.etag, "standard-etag", ocETag.debugDescription)
        }
    }

    func test_assemblyChecksumIsSentOnlyOnFinalMove() async throws {
        let host = "assembly-\(UUID().uuidString.lowercased())-201.test"
        let checksum = "SHA256:" + String(repeating: "a", count: 64)
        let options = NKRequestOptions()
        let (requests, continuation) = AsyncStream<URLRequest>.makeStream()
        ChunkedUploadURLProtocol.setHandler(forHost: host) { request in
            continuation.yield(request.request)
            return false
        }
        defer {
            continuation.finish()
            ChunkedUploadURLProtocol.setHandler(forHost: host, handler: nil)
        }

        let result = try await uploadThroughMockedAssembly(
            moveStatus: 201,
            host: host,
            options: options,
            assemblyChecksum: { checksum }
        )
        XCTAssertNil(result.error)
        XCTAssertEqual(result.file?.ocId, "assembled-file-id")
        XCTAssertNil(options.customHeader?["OC-Checksum"])

        continuation.finish()
        var methods: [String] = []
        for await request in requests {
            methods.append(request.httpMethod ?? "")
            let expectedChecksum = request.httpMethod == "MOVE" ? checksum : nil
            XCTAssertEqual(request.value(forHTTPHeaderField: "OC-Checksum"), expectedChecksum)
        }
        XCTAssertEqual(methods, ["PROPFIND", "MKCOL", "PUT", "MOVE"])
    }

    func test_chunkedUploadChecksOnlyTheDestinationETagOnMove() async throws {
        let cases: [(name: String, headerETag: String?, argumentETag: String?, serverETag: String, expectedStatus: Int)] = [
            ("Matching header", "\"upload-etag\"", nil, "\"upload-etag\"", 201),
            ("Stale argument", nil, "upload-etag", "\"changed-etag\"", 412),
            ("Argument overrides header", "\"other-etag\"", "\"upload-etag\"", "\"upload-etag\"", 201)
        ]

        for (name, headerETag, argumentETag, serverETag, expectedStatus) in cases {
            let host = "assembly-\(UUID().uuidString.lowercased())-201.test"
            var headers = ["X-Test-Header": "preserved"]
            headers["if-match"] = headerETag
            let options = NKRequestOptions(customHeader: headers, timeout: 31)
            let (requests, continuation) = AsyncStream<URLRequest>.makeStream()
            ChunkedUploadURLProtocol.setHandler(forHost: host) { request in
                continuation.yield(request.request)
                guard request.request.httpMethod == "MOVE",
                      let destination = request.request.value(forHTTPHeaderField: "Destination") else {
                    return false
                }

                let ifHeader = request.request.value(forHTTPHeaderField: "If")
                if ifHeader == "<\(destination)> ([\(serverETag)])" {
                    request.respond(status: 201, headers: ["OC-FileID": "assembled-file-id"])
                } else {
                    request.respond(status: 412)
                }
                return true
            }
            defer {
                continuation.finish()
                ChunkedUploadURLProtocol.setHandler(forHost: host, handler: nil)
            }

            let result = try await uploadThroughMockedAssembly(
                moveStatus: 201,
                host: host,
                options: options,
                ifMatch: argumentETag,
                destinationFileName: "report %.txt"
            )
            if expectedStatus == 201 {
                XCTAssertNil(result.error, name)
                XCTAssertEqual(result.file?.ocId, "assembled-file-id", name)
            } else {
                XCTAssertEqual(result.error?.errorCode, expectedStatus, name)
                XCTAssertEqual(result.error?.kind, .conflict, name)
                XCTAssertNil(result.file, name)
            }
            XCTAssertEqual(options.customHeader, headers, name)
            XCTAssertEqual(options.timeout, 31, name)

            continuation.finish()
            var methods: [String] = []
            for await request in requests {
                methods.append(request.httpMethod ?? "")
                let context = "\(name), \(request.httpMethod ?? "unknown method")"
                XCTAssertNil(request.value(forHTTPHeaderField: "If-Match"), context)
                XCTAssertEqual(request.value(forHTTPHeaderField: "X-Test-Header"), "preserved", context)
                if request.httpMethod == "MOVE" {
                    let destination = try XCTUnwrap(request.value(forHTTPHeaderField: "Destination"), context)
                    XCTAssertTrue(destination.hasSuffix("/report%20%25.txt"), context)
                    XCTAssertEqual(request.value(forHTTPHeaderField: "If"), "<\(destination)> ([\"upload-etag\"])", context)
                } else {
                    XCTAssertNil(request.value(forHTTPHeaderField: "If"), context)
                }
            }
            XCTAssertEqual(methods, ["PROPFIND", "MKCOL", "PUT", "MOVE"], name)
        }
    }

    func test_chunkedUploadRejectsUnsupportedETagConditions() async throws {
        let lockCondition = "</remote.php/dav/files/user/source.txt> (<opaquelocktoken:token>)"
        for etag in ["*", "W/\"weak\"", "\"closing]bracket\"", "\"one\", \"two\""] {
            let result = try await uploadThroughMockedAssembly(moveStatus: 201, ifMatch: etag)
            XCTAssertEqual(result.error, .invalidData)
        }

        let options = NKRequestOptions(customHeader: ["If": lockCondition])
        let combinedResult = try await uploadThroughMockedAssembly(
            moveStatus: 201,
            options: options,
            ifMatch: "\"upload-etag\""
        )
        XCTAssertEqual(combinedResult.error, .invalidData)

        let host = "assembly-\(UUID().uuidString.lowercased())-201.test"
        ChunkedUploadURLProtocol.setHandler(forHost: host) { request in
            if request.request.httpMethod == "MOVE" {
                XCTAssertEqual(request.request.value(forHTTPHeaderField: "If"), lockCondition)
            }
            return false
        }
        defer { ChunkedUploadURLProtocol.setHandler(forHost: host, handler: nil) }

        let lockOnlyResult = try await uploadThroughMockedAssembly(moveStatus: 201, host: host, options: options)
        XCTAssertNil(lockOnlyResult.error)
        XCTAssertEqual(lockOnlyResult.file?.ocId, "assembled-file-id")
    }

    func test_assemblyChecksumErrorStopsBeforeFinalMove() async throws {
        let host = "assembly-\(UUID().uuidString.lowercased())-201.test"
        let options = NKRequestOptions()
        let (requests, continuation) = AsyncStream<String>.makeStream()
        ChunkedUploadURLProtocol.setHandler(forHost: host) { request in
            continuation.yield(request.request.httpMethod ?? "")
            return false
        }
        defer {
            continuation.finish()
            ChunkedUploadURLProtocol.setHandler(forHost: host, handler: nil)
        }

        do {
            _ = try await uploadThroughMockedAssembly(
                moveStatus: 201,
                host: host,
                options: options,
                ifMatch: "expected-etag",
                assemblyChecksum: { throw CocoaError(.fileWriteUnknown) },
                assembling: { XCTFail("Assembly started after its preparation failed") }
            )
            XCTFail("The assembly checksum error should reach the caller")
        } catch let error as CocoaError {
            XCTAssertEqual(error.code, .fileWriteUnknown)
        }
        XCTAssertNil(options.customHeader?["If-Match"])

        continuation.finish()
        var methods: [String] = []
        for await method in requests {
            methods.append(method)
        }
        XCTAssertEqual(methods, ["PROPFIND", "MKCOL", "PUT"])
    }

    func test_assembledFile_withOCFileId_derivesNKFileFromHeaders() {
        let kit = makeKit()
        let headers: [AnyHashable: Any] = [
            "OC-FileID": "00000123oc9wxyzinstance",
            "OC-ETag": "\"abc123\"",
            "Date": "Wed, 07 Jun 2026 09:04:51 GMT"
        ]

        let file = kit.assembledFile(fromMoveResponseHeaders: headers,
                                     account: "user https://cloud.example.com",
                                     fileName: "1.1Gb.mp4",
                                     serverUrl: "https://cloud.example.com/remote.php/dav/files/user",
                                     size: 1_181_116_006,
                                     fallbackDate: nil)

        XCTAssertNotNil(file, "OC-FileID present should yield an NKFile, not nil")
        XCTAssertEqual(file?.ocId, "00000123oc9wxyzinstance")
        XCTAssertEqual(file?.etag, "abc123", "normalizedETag should strip the surrounding quotes")
        XCTAssertEqual(file?.size, 1_181_116_006)
        XCTAssertEqual(file?.fileName, "1.1Gb.mp4")
        XCTAssertEqual(file?.account, "user https://cloud.example.com")
    }

    func test_assembledFile_isCaseInsensitiveOnHeaderNames() {
        let kit = makeKit()
        // Lower-cased header keys must resolve the same as canonical casing.
        let headers: [AnyHashable: Any] = ["oc-fileid": "fid", "oc-etag": "\"e\""]

        let file = kit.assembledFile(fromMoveResponseHeaders: headers,
                                     account: "a", fileName: "f", serverUrl: "s", size: 1, fallbackDate: nil)

        XCTAssertEqual(file?.ocId, "fid")
        XCTAssertEqual(file?.etag, "e")
    }

    func test_assembledFile_prefersOCETagOverPlainETag() {
        let kit = makeKit()
        let headers: [AnyHashable: Any] = [
            "OC-FileID": "fid",
            "OC-ETag": "\"oc-etag-value\"",
            "ETag": "\"plain-etag-value\""
        ]

        let file = kit.assembledFile(fromMoveResponseHeaders: headers,
                                     account: "a", fileName: "f", serverUrl: "s", size: 1, fallbackDate: nil)

        XCTAssertEqual(file?.etag, "oc-etag-value", "OC-ETag should win over the standard ETag")
    }

    func test_assembledFile_fallsBackToPlainETagWhenNoOCETag() {
        let kit = makeKit()
        let headers: [AnyHashable: Any] = ["OC-FileID": "fid", "ETag": "\"plain\""]

        let file = kit.assembledFile(fromMoveResponseHeaders: headers,
                                     account: "a", fileName: "f", serverUrl: "s", size: 1, fallbackDate: nil)

        XCTAssertEqual(file?.etag, "plain")
    }

    func test_assembledFile_withoutOCFileId_returnsNilToTriggerReadbackFallback() {
        let kit = makeKit()
        let headers: [AnyHashable: Any] = ["ETag": "\"x\""] // no OC-FileID (e.g. 202 async assembly)

        let file = kit.assembledFile(fromMoveResponseHeaders: headers,
                                     account: "a", fileName: "f", serverUrl: "s", size: 1, fallbackDate: nil)

        XCTAssertNil(file, "Absent OC-FileID must return nil so the caller falls back to a read-back")
    }

    func test_assembledFile_withNilHeaders_returnsNil() {
        let kit = makeKit()

        let file = kit.assembledFile(fromMoveResponseHeaders: nil,
                                     account: "a", fileName: "f", serverUrl: "s", size: 1, fallbackDate: nil)

        XCTAssertNil(file)
    }

    func test_assembledFile_usesFallbackDateWhenNoDateHeader() {
        let kit = makeKit()
        let fallback = Date(timeIntervalSince1970: 1_000_000)
        let headers: [AnyHashable: Any] = ["OC-FileID": "fid"] // no Date header

        let file = kit.assembledFile(fromMoveResponseHeaders: headers,
                                     account: "a", fileName: "f", serverUrl: "s", size: 1, fallbackDate: fallback)

        XCTAssertEqual(file?.date, fallback)
    }
}
