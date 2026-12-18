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
            ("/nextcloud", "/nextcloud", "/%6Eextcloud"),
            ("/instance//nextcloud", "/instance//nextcloud", "/instance//nextcloud"),
            ("/instance//nextcloud", "/instance/nextcloud", "/instance/nextcloud"),
            ("/instance//nextcloud%20install", "/instance//nextcloud%2520install", "/instance//nextcloud%20install"),
            ("/instance//nextcloud%20install", "/instance/nextcloud%2520install", "/instance/nextcloud%20install")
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
        let requestedWebroot = try #require(webroot.requestPrefix.removingPercentEncoding)
        let requestedPath = requestedWebroot + folderPath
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
            #expect(target.path == requestedWebroot + filesPath)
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
        ("/instance//nextcloud", "/instance//nextcloud", "/instance//nextcloud"),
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
