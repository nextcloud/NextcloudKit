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
            ("/instance//nextcloud%20install", "/instance//nextcloud%2520install", "/instance//nextcloud%20install")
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
