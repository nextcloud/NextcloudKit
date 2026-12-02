// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Nextcloud contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing
@testable import NextcloudKit

struct WebDAVParentPathTests {
    @Test
    func preservesUnicodePrependAtEndOfParentPath() async throws {
        let xml = """
        <d:multistatus xmlns:d="DAV:" xmlns:oc="http://owncloud.org/ns">
          <d:response>
            <d:href>/remote.php/dav/files/user/Docs%D8%80/document.txt</d:href>
            <d:propstat>
              <d:prop><oc:id>00000042instance</oc:id></d:prop>
              <d:status>HTTP/1.1 200 OK</d:status>
            </d:propstat>
          </d:response>
        </d:multistatus>
        """
        let common = NKCommon()
        let server = "https://example.invalid"
        let session = NKSession(
            nkCommonInstance: common,
            urlBase: server,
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

        #expect(files.count == 1)
        let file = try #require(files.first)
        let parentPath = "/remote.php/dav/files/user/Docs\u{0600}"
        #expect(file.fileName == "document.txt")
        #expect(file.serverUrl.utf8.elementsEqual((server + parentPath).utf8))
        #expect(file.path.utf8.elementsEqual((parentPath + "/").utf8))
    }
}
