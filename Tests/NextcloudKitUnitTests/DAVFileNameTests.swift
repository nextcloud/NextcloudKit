// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Marino Faggiana
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing
@testable import NextcloudKit

@Suite("DAV file names")
struct DAVFileNameTests {
    @Test("Escaped names are decoded")
    func decodesNames() {
        #expect(davFileName(fromComponent: "document.txt") == "document.txt")
        #expect(davFileName(fromComponent: "My%20File%20(1).txt") == "My File (1).txt")
        #expect(davFileName(fromComponent: "%E2%82%AC.pdf") == "€.pdf")
        #expect(davFileName(fromComponent: "..hidden") == "..hidden")
        #expect(davFileName(fromComponent: "a..b") == "a..b")
    }

    @Test("A decoded name is always a single path component")
    func keepsSinglePathComponent() {
        #expect(davFileName(fromComponent: "..%2F..%2Fdocument.txt") == "..%2F..%2Fdocument.txt")
        #expect(davFileName(fromComponent: "a%2fb") == "a%2fb")
        #expect(davFileName(fromComponent: "sub%2F%CC%81file.txt") == "sub%2F%CC%81file.txt")
        #expect(davFileName(fromComponent: "%2E%2E") == "%2E%2E")
        #expect(davFileName(fromComponent: "..") == "%2E%2E")
        #expect(davFileName(fromComponent: ".") == "%2E")
    }

    @Test("PROPFIND entries keep a single component name")
    func propfindName() async throws {
        let xml = """
        <d:multistatus xmlns:d="DAV:" xmlns:oc="http://owncloud.org/ns">
          <d:response>
            <d:href>/remote.php/dav/files/user/Docs/..%2F..%2Fdocument.txt</d:href>
            <d:propstat>
              <d:prop><oc:id>00000042instance</oc:id></d:prop>
              <d:status>HTTP/1.1 200 OK</d:status>
            </d:propstat>
          </d:response>
        </d:multistatus>
        """
        let common = NKCommon()
        let session = NKSession(
            nkCommonInstance: common,
            urlBase: "https://example.invalid",
            user: "user",
            userId: "user",
            password: "",
            account: UUID().uuidString,
            userAgent: "NextcloudKitTests",
            groupIdentifier: "",
            httpMaximumConnectionsPerHost: 1,
            httpMaximumConnectionsPerHostInDownload: 1,
            httpMaximumConnectionsPerHostInUpload: 1
        )
        let files = await NKDataFileXML(nkCommonInstance: common).convertDataFile(
            xmlData: Data(xml.utf8),
            nkSession: session,
            rootFileName: common.rootFileName,
            showHiddenFiles: true,
            includeHiddenFiles: [],
            requestURL: nil
        )

        let file = try #require(files.first)
        #expect(file.fileName == "..%2F..%2Fdocument.txt")
        #expect(!file.fileName.contains("/"))
    }
}
