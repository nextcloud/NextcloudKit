// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Claudio Cambra
// SPDX-License-Identifier: GPL-3.0-or-later

import Alamofire
import Foundation
import Testing
@testable import NextcloudKit

struct WebDAVReadUnitTests {
    @Test(
        arguments: [
            ("/nextcloud install", "/nextcloud%20install", "/nextcloud install"),
            ("/nextcloud install", "/nextcloud%20install", "/nextcloud%20install"),
            ("/nextcloud%20install", "/nextcloud%2520install", "/nextcloud%20install"),
            ("/nextcloud%20install", "/nextcloud%2520install", "/nextcloud%2520install"),
            ("/café", "/caf%C3%A9", "/caf%c3%a9"),
            ("/\u{0301}name", "/%CC%81name", "/\u{0301}name"),
            ("/nextcloud", "/nextcloud", "/%6Eextcloud")
        ],
        [true, false]
    )
    func readFileOrFolderRoundTripsWebroot(
        webroot: (configuredPath: String, requestPrefix: String, hrefPrefix: String),
        listRoot: Bool
    ) async throws {
        let host = "webdav-\(UUID().uuidString.lowercased()).invalid"
        let origin = "https://\(host)"
        let account = UUID().uuidString
        let kit = makeKit(account: account, baseURL: origin + webroot.configuredPath)
        let filesPath = "/remote.php/dav/files/"
        let folderPath = filesPath + "backend user" + (listRoot ? "" : "/folder %20name")
        let encodedFolderPath = filesPath + "backend%20user" + (listRoot ? "" : "/folder%20%2520name")
        let targetHref = webroot.hrefPrefix + encodedFolderPath
        let rootResponse = listRoot ? """
          <d:response>
            <d:href>\(targetHref)/</d:href>
            <d:propstat>
              <d:prop><d:resourcetype><d:collection/></d:resourcetype></d:prop>
              <d:status>HTTP/1.1 200 OK</d:status>
            </d:propstat>
          </d:response>
        """ : ""
        let xml = """
        <d:multistatus xmlns:d="DAV:">
        \(rootResponse)
          <d:response>
            <d:href>\(targetHref)/child%25.txt</d:href>
            <d:propstat>
              <d:prop><d:getcontenttype>text/plain</d:getcontenttype></d:prop>
              <d:status>HTTP/1.1 200 OK</d:status>
            </d:propstat>
          </d:response>
        </d:multistatus>
        """
        TestURLProtocol.setReply(status: 207, data: Data(xml.utf8), forHost: host)
        defer { TestURLProtocol.reset(forHost: host) }
        let requestedPath = webroot.configuredPath + folderPath
        let expectedURL = origin + webroot.requestPrefix + encodedFolderPath

        let result = await kit.readFileOrFolderAsync(
            serverUrlFileName: origin + requestedPath,
            depth: "1",
            account: account
        )

        #expect(result.error == .success)
        #expect(result.responseData?.request?.httpMethod == "PROPFIND")
        #expect(result.responseData?.request?.url?.absoluteString == expectedURL)
        let target = try #require(result.files?.first)
        if listRoot {
            #expect(target.fileName == kit.nkCommonInstance.rootFileName)
            #expect(target.path == webroot.configuredPath + filesPath)
        }
        let child = try #require(result.files?.last)
        #expect(child.fileName == "child%.txt")
        #expect(child.path == requestedPath + "/")
        #expect(target.serverUrl == origin + requestedPath)
        #expect(child.serverUrl == origin + requestedPath)

        let repeated = await kit.readFileOrFolderAsync(
            serverUrlFileName: target.serverUrl,
            depth: "1",
            account: account
        )

        #expect(repeated.error == .success)
        #expect(repeated.responseData?.request?.httpMethod == "PROPFIND")
        #expect(repeated.responseData?.request?.url?.absoluteString == expectedURL)
    }

    private func readLock(
        _ responses: String,
        depth: String = "0",
        options: NKRequestOptions = NKRequestOptions(),
        requestBody: Data? = nil,
        status: Int = 207
    ) async throws -> (files: [NKFile], body: String, error: NKError) {
        let host = "lock-\(UUID().uuidString.lowercased()).invalid"
        let account = UUID().uuidString
        let origin = "https://\(host)"
        let kit = makeKit(account: account, baseURL: origin)
        let xml = """
        <multistatus xmlns="DAV:" xmlns:o="http://owncloud.org/ns" xmlns:n="http://nextcloud.org/ns">
            \(responses)
        </multistatus>
        """
        TestURLProtocol.setReply(status: status, data: Data(xml.utf8), forHost: host)
        defer { TestURLProtocol.reset(forHost: host) }
        let result = await kit.readFileOrFolderAsync(
            serverUrlFileName: origin + "/remote.php/dav/files/backend user/doc",
            depth: depth,
            requestBody: requestBody,
            account: account,
            options: options
        )
        let request = try #require(result.responseData?.request)
        #expect(request.httpMethod == "PROPFIND")
        #expect(request.value(forHTTPHeaderField: "Depth") == depth)
        return (result.files ?? [], String(decoding: try #require(request.httpBody), as: UTF8.self), result.error)
    }

    private static func lockResponse(
        _ properties: String,
        name: String = "doc",
        id: String? = nil,
        lock: String = "<n:lock>1</n:lock>",
        status: Int = 200,
        lockStatus: Int = 200
    ) -> String {
        let identity = id ?? "<o:id>\(name)</o:id>"
        return """
        <response>
            <href>/remote.php/dav/files/backend%20user/\(name)</href>
            <propstat><prop>\(identity)\(lock)</prop><status>HTTP/1.1 \(lockStatus) OK</status></propstat>
            <propstat><prop>\(properties)</prop><status>HTTP/1.1 \(status) Result</status></propstat>
        </response>
        """
    }

    private static let token = "<n:lock-token>files_lock/a&amp;b</n:lock-token>"

    @Test(arguments: ["0", "1"])
    func readsLockTokensByDefault(depth: String) async throws {
        let child = Self.lockResponse("<n:lock-token>second</n:lock-token>", name: "doc/child")
        let response = Self.lockResponse(Self.token) + (depth == "1" ? child : "")
        let result = try await readLock(response, depth: depth)
        #expect(result.error == .success)
        #expect(result.body.contains("<lock-token xmlns=\"http://nextcloud.org/ns\"/>"))
        #expect(result.body.contains(NKProperties.id.rawValue))
        #expect(result.body.contains(NKProperties.getetag.rawValue))
        let file = try #require(result.files.first)
        #expect(file.ocId == "doc")
        #expect(file.lock)
        #expect(file.lockToken == "files_lock/a&b")
        #expect(file.explicitLockProperties.contains(.lockToken))
        if depth == "1" {
            #expect(result.files.last?.lockToken == "second")
            #expect(result.files.last?.explicitLockProperties.contains(.lockToken) == true)
        }
    }

    @Test(arguments: [
        lockResponse(""),
        lockResponse("<n:lock-token/>"),
        lockResponse(token + token),
        lockResponse("<n:lock-token xmlns:n=\"urn:other\">secret</n:lock-token>"),
        lockResponse(token, status: 404)
    ])
    func ignoresMissingOrUnavailableLockTokens(_ xml: String) async throws {
        let result = try await readLock(xml)
        let file = try #require(result.files.first)
        #expect(file.lockToken == nil)
        #expect(!file.explicitLockProperties.contains(.lockToken))
    }

    @Test(arguments: [
        (NKProperties.lockToken, lockResponse("<n:lock-token>files_lock/<n:other/>new-token</n:lock-token>")),
        (.lockToken, lockResponse("<n:lock-token>files_lock/new-token<![CDATA[other]]></n:lock-token>")),
        (.lockToken, lockResponse("<nc:lock-token>files_lock/new-token</nc:lock-token>")),
        (.lockToken, lockResponse(token).replacingOccurrences(of: "HTTP/1.1 200 Result", with: "invalid 200 Result")),
        (.id, lockResponse(token, id: "")),
        (.id, lockResponse(token, id: "<o:id>doc</o:id><o:id>doc</o:id>")),
        (.id, lockResponse(token, id: "<oc:id>doc</oc:id>")),
        (.id, lockResponse(token, id: "<o:id>doc<o:other/></o:id>")),
        (.id, lockResponse(token, id: "<o:id>doc<![CDATA[other]]></o:id>")),
        (.lock, lockResponse(token, lock: "<n:lock>2</n:lock>")),
        (.lock, lockResponse("", lock: "<n:lock/>", lockStatus: 201)),
        (.lock, lockResponse("", lock: "<n:lock/>", lockStatus: 404)),
        (.lock, lockResponse("", lock: "<n:lock/><n:lock/>")),
        (.lock, lockResponse("", lock: "<n:lock><n:other/></n:lock>")),
        (.lock, lockResponse("", lock: "<n:lock><![CDATA[1]]></n:lock>")),
        (.lockownertype, lockResponse("<n:lock-owner-type>02</n:lock-owner-type>")),
        (.lockownertype, lockResponse("<n:lock-owner-type>0</n:lock-owner-type><n:lock-owner-type>2</n:lock-owner-type>")),
        (.getetag, lockResponse("<getetag>\"after\"-lock\"</getetag>"))
    ])
    func ambiguousPropertiesAreNotExplicit(property: NKProperties, response: String) async throws {
        let result = try await readLock(response)
        let file = try #require(result.files.first)
        #expect(!file.explicitLockProperties.contains(property))
    }

    @Test func truncatedResponseDiscardsThePartialListing() async throws {
        let result = try await readLock(Self.lockResponse(Self.token) + "<response>")
        #expect(result.files.isEmpty)
    }

    @Test(arguments: [true, false])
    func tokenRequestKeepsTheSelectedProperties(removeToken: Bool) async throws {
        let options = NKRequestOptions(
            createProperties: [.id, .getetag, .lockToken],
            removeProperties: removeToken ? [.getetag, .lockToken] : [.getetag]
        )
        let response = Self.lockResponse(removeToken ? "" : Self.token)
        let result = try await readLock(response, options: NKRequestOptions(copying: options))
        #expect(result.body.contains(NKProperties.id.rawValue))
        #expect(!result.body.contains("getetag"))
        #expect(result.body.contains(NKProperties.lockToken.rawValue) == !removeToken)
        let file = try #require(result.files.first)
        #expect(file.lockToken == (removeToken ? nil : "files_lock/a&b"))
    }

    @Test(arguments: [(200, 200), (200, 201), (201, 201)], ["0", "1"])
    func explicitPropertiesPreserveListingValues(status: (lock: Int, details: Int), depth: String) async throws {
        let properties = """
        <n:lock-owner>user</n:lock-owner><n:lock-owner-type>2</n:lock-owner-type>
        <getetag>"v1"</getetag>\(Self.token)
        """
        let response = Self.lockResponse(properties, status: status.details, lockStatus: status.lock)
        let result = try await readLock(response, depth: depth)
        let file = try #require(result.files.first)
        #expect(file.ocId == "doc")
        #expect(file.etag == "v1")
        #expect(file.lock)
        #expect(file.lockOwner == "user")
        #expect(file.lockOwnerType == 2)
        #expect(file.lockToken == "files_lock/a&b")

        var expected: Set<NKProperties> = status.lock == 200 ? [.lock, .id] : []
        if status.details == 200 {
            expected.formUnion([.lockowner, .lockownertype, .getetag, .lockToken])
        }
        #expect(file.explicitLockProperties == expected)
    }

    @Test func distinguishesMissingLockFieldsFromDefaults() async throws {
        let response = Self.lockResponse(Self.token)
        let locked = try await readLock(response)
        let file = try #require(locked.files.first)
        #expect(file.lock)
        #expect(!file.explicitLockProperties.contains(.lockownertype))
        #expect(file.lockOwnerType == 0)

        let user = try await readLock(Self.lockResponse("<n:lock-owner-type>0</n:lock-owner-type>"))
        #expect(user.files.first?.lockOwnerType == 0)
        #expect(user.files.first?.explicitLockProperties.contains(.lockownertype) == true)

        let missing = try await readLock(Self.lockResponse(Self.token, lock: ""))
        #expect(missing.files.first?.lock == false)
        #expect(missing.files.first?.explicitLockProperties.contains(.lock) == false)

        let unlocked = try await readLock(Self.lockResponse(Self.token, lock: "<n:lock>0</n:lock>"))
        #expect(unlocked.files.first?.lock == false)
        #expect(unlocked.files.first?.explicitLockProperties.contains(.lock) == true)
    }

    @Test(arguments: ["0", "1"])
    func emptyLockExplicitlyReportsAnUnlockedFile(depth: String) async throws {
        let result = try await readLock(Self.lockResponse("", lock: "<n:lock/>"), depth: depth)
        let file = try #require(result.files.first)
        #expect(!file.lock)
        #expect(file.explicitLockProperties == [.id, .lock])
    }

    @Test func readsTokenWithoutRequestingAnID() async throws {
        let response = Self.lockResponse(Self.token, id: "")
        let result = try await readLock(response, options: NKRequestOptions(createProperties: [.lockToken]))
        #expect(!result.body.contains(NKProperties.id.rawValue))
        #expect(result.body.contains(NKProperties.lockToken.rawValue))
        #expect(result.files.first?.lockToken == "files_lock/a&b")
    }

    @Test(arguments: [nil, [.id, .lockToken]] as [[NKProperties]?])
    func listingsIncludeLockTokens(properties: [NKProperties]?) {
        let xml = NKDataFileXML(nkCommonInstance: NextcloudKit.shared.nkCommonInstance)
        for body in [
            xml.requestBodyTrash,
            xml.getRequestBodyFileListingFavorites(createProperties: properties),
            xml.getRequestBodyFileListingTag(tagId: "42", createProperties: properties),
            xml.getRequestBodySearchFileName(createProperties: properties),
            xml.getRequestBodySearchFileId(createProperties: properties),
            xml.getRequestBodySearchMedia(createProperties: properties)
        ] {
            #expect(body.contains(NKProperties.id.rawValue))
            #expect(body.contains(NKProperties.lockToken.rawValue))
        }
    }

    @Test func lockReadRespectsCustomRequestAndServerErrors() async throws {
        let body = "<d:propfind xmlns:d=\"DAV:\"><d:allprop/></d:propfind>"
        let result = try await readLock(Self.lockResponse(Self.token), requestBody: Data(body.utf8), status: 503)
        #expect(result.body == body)
        #expect(result.error.errorCode == 503)
        #expect(result.files.isEmpty)
    }

    private static let trashPath = "/my%20cloud/remote.php/dav/trashbin/backend%20user/trash/"

    private static func trashResponse(_ href: String, type: String = "", status: String = "200 OK") -> String {
        """
        <response>
          <href>\(href)</href>
          <propstat>
            <prop><resourcetype>\(type)</resourcetype></prop>
            <status>HTTP/1.1 \(status)</status>
          </propstat>
        </response>
        """
    }

    private static let trashRoot = trashResponse(trashPath, type: "<collection/>")

    private func listTrash(_ xml: String, folder: String? = nil) async -> (items: [NKTrash]?, error: NKError) {
        let host = "trash-\(UUID().uuidString.lowercased()).invalid"
        let account = UUID().uuidString
        let kit = makeKit(account: account, baseURL: "https://\(host)/my cloud")
        TestURLProtocol.setReply(status: 207, data: Data(xml.utf8), forHost: host)
        defer { TestURLProtocol.reset(forHost: host) }

        let result = await kit.listingTrashAsync(filename: folder, showHiddenFiles: true, account: account)
        let request = result.responseData?.request
        #expect(request?.httpMethod == "PROPFIND")
        #expect(request?.value(forHTTPHeaderField: "Depth") == "1")
        #expect(request?.url?.absoluteString == "https://\(host)" + Self.trashPath + (folder?.urlEncoded ?? ""))
        return (result.items, result.error)
    }

    @Test(arguments: [
        "<html>Login required</html>",
        "<multistatus xmlns=\"DAV:\">",
        "<multistatus xmlns=\"DAV:\"/>",
        "<multistatus xmlns=\"urn:other\">\(trashRoot)</multistatus>"
    ])
    func rejectsInvalidTrashDocuments(_ body: String) async {
        let result = await listTrash(body)
        #expect(result.error == .xmlError)
        #expect(result.items == nil)
    }

    private static let invalidTrashResponses: [String] = [
        trashResponse("/other/remote.php/dav/trashbin/backend%20user/trash/", type: "<collection/>"),
        trashResponse("/other/", type: "<collection/>"),
        trashResponse(trashPath),
        trashResponse(trashPath, type: "<collection/>", status: "403 Forbidden"),
        trashRoot + trashRoot,
        trashRoot + trashResponse("/other/report.txt"),
        trashRoot + trashResponse("https://elsewhere.invalid" + trashPath + "report.txt"),
        trashRoot + trashResponse(trashPath + "report.txt?download"),
        trashRoot + trashResponse(trashPath + "%2E%2E"),
        trashRoot + trashResponse(trashPath + "sub/report.txt"),
        trashRoot + trashResponse(trashPath + "sub%2Freport.txt"),
        trashRoot + trashResponse(trashPath + "sub%2F%CC%81file.txt"),
        trashRoot + trashResponse(trashPath + "valid") + trashResponse(trashPath + "report.txt", status: "404 Not Found"),
        trashRoot + "<response><href>\(trashPath)report.txt</href></response>"
    ]

    @Test(arguments: invalidTrashResponses)
    func rejectsIncompleteOrUnrelatedTrashResponses(_ responses: String) async {
        let result = await listTrash("<multistatus xmlns=\"DAV:\">\(responses)</multistatus>")
        #expect(result.error == .xmlError)
        #expect(result.items == nil)
    }

    @Test
    func acceptsAnEmptyTrashCollection() async {
        let result = await listTrash("<multistatus xmlns=\"DAV:\">\(Self.trashRoot)</multistatus>")
        #expect(result.error == .success)
        #expect(result.items?.isEmpty == true)
    }

    @Test
    func listsTheRequestedTrashFolderRegardlessOfResponseOrder() async throws {
        let path = Self.trashPath + "old%20files/"
        let result = await listTrash(
            """
            <multistatus xmlns="DAV:">
              \(Self.trashResponse(path + "100%25.txt"))
              \(Self.trashResponse(path, type: "<collection/>"))
              \(Self.trashResponse(path + "folder/", type: "<collection/>"))
            </multistatus>
            """,
            folder: "old files"
        )
        #expect(result.error == .success)
        let items = try #require(result.items)
        #expect(items.map(\.fileName) == ["100%.txt", "folder"])
        #expect(items.map(\.directory) == [false, true])
        #expect(items.first?.filePath.hasSuffix("/my cloud/remote.php/dav/trashbin/backend user/trash/old files/") == true)
    }

    @Test(arguments: [
        ("/nextcloud install", "/nextcloud install", "/nextcloud install"),
        ("/nextcloud install", "/nextcloud%20install", "/nextcloud install"),
        ("/nextcloud%20install", "/nextcloud%20install", "/nextcloud%20install"),
        ("/nextcloud%20install", "/nextcloud%2520install", "/nextcloud%20install"),
        ("/my cloud/", "/my cloud", "/my cloud"),
        ("/my%20cloud/", "/my%20cloud", "/my%20cloud"),
        ("/my cloud//here", "/my cloud/here", "/my cloud/here"),
        ("/sub/./cloud", "/sub/cloud", "/sub/cloud"),
        ("/sub/../cloud", "/cloud", "/cloud"),
        ("/sub/../my cloud", "/my cloud", "/my cloud"),
        ("/sub/../cloud", "/sub/../cloud", "/cloud")
    ])
    func trashWebroot(_ paths: (configured: String, returned: String, expected: String)) async throws {
        let host = "trash-\(UUID().uuidString.lowercased()).invalid"
        let account = UUID().uuidString
        let origin = "https://\(host)"
        let kit = makeKit(account: account, baseURL: origin + paths.configured)
        let path = paths.returned + "/remote.php/dav/trashbin/backend%20user/trash/"
        let xml = """
        <multistatus xmlns="DAV:">
          \(Self.trashResponse(path, type: "<collection/>"))
          \(Self.trashResponse(path + "a%20file.txt.d1"))
        </multistatus>
        """
        TestURLProtocol.setReply(status: 207, data: Data(xml.utf8), forHost: host)
        defer { TestURLProtocol.reset(forHost: host) }

        let result = await kit.listingTrashAsync(showHiddenFiles: true, account: account)
        #expect(result.responseData?.request?.httpMethod == "PROPFIND")
        #expect(result.error == .success)
        let item = try #require(result.items?.first)
        #expect(item.fileName == "a file.txt.d1")
        #expect(item.filePath == origin + paths.expected + "/remote.php/dav/trashbin/backend user/trash/")
    }

    private func makeKit(account: String, baseURL: String) -> NextcloudKit {
        let kit = NextcloudKit()
        let configuration = URLSessionConfiguration.af.default
        configuration.protocolClasses = [TestURLProtocol.self]
        let session = NKSession(
            nkCommonInstance: kit.nkCommonInstance,
            urlBase: baseURL,
            user: "login@example.invalid",
            userId: "backend user",
            password: "password",
            account: account,
            userAgent: "NextcloudKit unit test",
            groupIdentifier: "",
            httpMaximumConnectionsPerHost: 6,
            httpMaximumConnectionsPerHostInDownload: 6,
            httpMaximumConnectionsPerHostInUpload: 6,
            sessionDataOverride: Session(configuration: configuration)
        )
        kit.nkCommonInstance.nksessions.append(session)
        return kit
    }
}
