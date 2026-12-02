// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Claudio Cambra
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing
@testable import NextcloudKit

struct FilesRootResponseTests {
    @Test(
        arguments: [
            ("backend-user", "backend-user"),
            ("backend user", "backend%20user"),
            ("", "login%40example.invalid")
        ],
        [
            ("", "", ""),
            ("/nextcloud", "/nextcloud", "/nextcloud"),
            ("/\u{0301}name", "/%CC%81name", "/\u{0301}name"),
            ("/nextcloud install", "/nextcloud%20install", "/nextcloud install"),
            ("/nextcloud install", "/nextcloud%20install", "/nextcloud%20install"),
            ("/nextcloud%20install", "/nextcloud%2520install", "/nextcloud%20install"),
            ("/nextcloud%20install", "/nextcloud%2520install", "/nextcloud%2520install"),
            ("/a /b%FF", "/a%20/b%25FF", "/a%20/b%25FF")
        ]
    )
    func identifiesFilesRoot(
        user: (id: String, hrefComponent: String),
        webroot: (configuredPath: String, requestPrefix: String, hrefPrefix: String)
    ) async throws {
        let common = NKCommon()
        let origin = "https://example.invalid"
        let session = NKSession(
            nkCommonInstance: common,
            urlBase: origin + webroot.configuredPath + "/",
            user: "login@example.invalid",
            userId: user.id,
            password: "",
            account: UUID().uuidString,
            userAgent: "NextcloudKitTests",
            groupIdentifier: "",
            httpMaximumConnectionsPerHost: 1,
            httpMaximumConnectionsPerHostInDownload: 1,
            httpMaximumConnectionsPerHostInUpload: 1
        )
        let davPath = "/remote.php/dav/files/"
        let expectedUserID = try #require(user.hrefComponent.removingPercentEncoding)
        let requestUser = try #require(expectedUserID.urlEncoded)
        let requestURL = try #require(URL(string: origin + webroot.requestPrefix + davPath + requestUser))
        let rootHref = webroot.hrefPrefix + davPath + user.hrefComponent + "/"
        let xml = """
        <d:multistatus xmlns:d="DAV:" xmlns:oc="http://owncloud.org/ns">
          <d:response>
            <d:href>\(rootHref)</d:href>
            <d:propstat>
              <d:prop>
                <d:resourcetype><d:collection/></d:resourcetype>
                <oc:id>00000042instance</oc:id>
                <oc:fileid>42</oc:fileid>
              </d:prop>
              <d:status>HTTP/1.1 200 OK</d:status>
            </d:propstat>
          </d:response>
          <d:response>
            <d:href>\(rootHref)!todo.txt</d:href>
            <d:propstat>
              <d:prop>
                <oc:id>00000046instance</oc:id>
                <oc:fileid>46</oc:fileid>
              </d:prop>
              <d:status>HTTP/1.1 200 OK</d:status>
            </d:propstat>
          </d:response>
          <d:response>
            <d:href>\(rootHref)\(user.hrefComponent)/</d:href>
            <d:propstat>
              <d:prop>
                <d:resourcetype><d:collection/></d:resourcetype>
                <oc:id>00000043instance</oc:id>
                <oc:fileid>43</oc:fileid>
              </d:prop>
              <d:status>HTTP/1.1 200 OK</d:status>
            </d:propstat>
          </d:response>
          <d:response>
            <d:href>\(webroot.hrefPrefix)/remote.php/dav%2Ffiles/\(user.hrefComponent)/</d:href>
            <d:propstat>
              <d:prop>
                <d:resourcetype><d:collection/></d:resourcetype>
                <oc:id>00000044instance</oc:id>
              </d:prop>
              <d:status>HTTP/1.1 200 OK</d:status>
            </d:propstat>
          </d:response>
          <d:response>
            <d:href>\(webroot.hrefPrefix)/remote.php/dav/files/other-user/</d:href>
            <d:propstat>
              <d:prop>
                <d:resourcetype><d:collection/></d:resourcetype>
                <oc:id>00000045instance</oc:id>
                <oc:fileid>45</oc:fileid>
              </d:prop>
              <d:status>HTTP/1.1 200 OK</d:status>
            </d:propstat>
          </d:response>
          <d:response>
            <d:href>/a%20/b%FF/remote.php/dav/files/\(user.hrefComponent)/</d:href>
            <d:propstat>
              <d:prop>
                <oc:id>00000047instance</oc:id>
              </d:prop>
              <d:status>HTTP/1.1 200 OK</d:status>
            </d:propstat>
          </d:response>
        </d:multistatus>
        """

        let files = await NKDataFileXML(nkCommonInstance: common).convertDataFile(
            xmlData: Data(xml.utf8),
            nkSession: session,
            rootFileName: common.rootFileName,
            showHiddenFiles: true,
            includeHiddenFiles: [],
            requestURL: requestURL
        )

        #expect(files.count == 6)
        let root = try #require(files.first { $0.ocId == "00000042instance" })
        let child = try #require(files.first { $0.ocId == "00000043instance" })
        let rootURL = origin + webroot.configuredPath + davPath + expectedUserID
        let firstRootListingEntry = files.first { $0.serverUrl == rootURL }
        #expect(firstRootListingEntry?.ocId == root.ocId)
        #expect(root.fileName == common.rootFileName)
        #expect(root.serverUrl == rootURL)
        #expect(root.directory)
        #expect(root.fileId == "42")
        #expect(child.fileName == expectedUserID)
        #expect(child.serverUrl == rootURL)
        #expect(child.directory)
        #expect(child.fileId == "43")
        let punctuationChild = try #require(files.first { $0.ocId == "00000046instance" })
        #expect(punctuationChild.fileName == "!todo.txt")
        #expect(punctuationChild.serverUrl == rootURL)
        let differentParent = try #require(files.first { $0.ocId == "00000044instance" })
        #expect(differentParent.fileName == expectedUserID)
        let differentUser = try #require(files.first { $0.ocId == "00000045instance" })
        #expect(differentUser.fileName == "other-user")
        let invalidWebroot = try #require(files.first { $0.ocId == "00000047instance" })
        #expect(invalidWebroot.fileName == expectedUserID)
    }
}
