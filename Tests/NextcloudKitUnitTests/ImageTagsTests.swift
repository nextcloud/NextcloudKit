// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Marino Faggiana
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing
@testable import NextcloudKit

struct ImageTagsTests {
    @Test func parsesImageTagsAndSkipsTheCollection() {
        // As answered by a Nextcloud 33 server for /remote.php/dav/systemtags-assigned/image.
        let xml = """
        <d:multistatus xmlns:d="DAV:" xmlns:oc="http://owncloud.org/ns" xmlns:nc="http://nextcloud.org/ns">
          <d:response>
            <d:href>/remote.php/dav/systemtags-assigned/image/</d:href>
            <d:propstat>
              <d:prop><oc:id/><oc:display-name/><nc:color/><nc:files-assigned/><nc:reference-fileid/></d:prop>
              <d:status>HTTP/1.1 404 Not Found</d:status>
            </d:propstat>
          </d:response>
          <d:response>
            <d:href>/remote.php/dav/systemtags-assigned/image/162041106559733760/</d:href>
            <d:propstat>
              <d:prop>
                <oc:id>162041106559733760</oc:id>
                <oc:display-name>Beach</oc:display-name>
                <nc:color/>
                <nc:files-assigned>6</nc:files-assigned>
                <nc:reference-fileid>411</nc:reference-fileid>
              </d:prop>
              <d:status>HTTP/1.1 200 OK</d:status>
            </d:propstat>
          </d:response>
        </d:multistatus>
        """
        let tags = NKTag.parse(xmlData: Data(xml.utf8))
        #expect(tags == [NKTag(id: "162041106559733760", name: "Beach", color: nil, filesAssigned: 6, referenceFileId: "411")])
    }

    @Test func plainTagListingHasNoCountOrCover() {
        let xml = """
        <d:multistatus xmlns:d="DAV:" xmlns:oc="http://owncloud.org/ns" xmlns:nc="http://nextcloud.org/ns">
          <d:response>
            <d:href>/remote.php/dav/systemtags/7</d:href>
            <d:propstat>
              <d:prop><oc:id>7</oc:id><oc:display-name>Receipts</oc:display-name><nc:color>336699</nc:color></d:prop>
              <d:status>HTTP/1.1 200 OK</d:status>
            </d:propstat>
          </d:response>
        </d:multistatus>
        """
        #expect(NKTag.parse(xmlData: Data(xml.utf8)) == [NKTag(id: "7", name: "Receipts", color: "#336699")])
    }

    @Test func readsTheSuccessfulPropstatWhenItComesSecond() {
        let xml = """
        <d:multistatus xmlns:d="DAV:" xmlns:oc="http://owncloud.org/ns" xmlns:nc="http://nextcloud.org/ns">
          <d:response>
            <d:href>/remote.php/dav/systemtags-assigned/image/42/</d:href>
            <d:propstat>
              <d:prop><nc:color/></d:prop>
              <d:status>HTTP/1.1 404 Not Found</d:status>
            </d:propstat>
            <d:propstat>
              <d:prop><oc:id>42</oc:id><oc:display-name>Mountains</oc:display-name><nc:files-assigned>3</nc:files-assigned></d:prop>
              <d:status>HTTP/1.1 200 OK</d:status>
            </d:propstat>
          </d:response>
        </d:multistatus>
        """
        #expect(NKTag.parse(xmlData: Data(xml.utf8)) == [NKTag(id: "42", name: "Mountains", color: nil, filesAssigned: 3)])
    }

    @Test func tagFilterRequestFiltersBySystemTag() {
        let body = NKDataFileXML(nkCommonInstance: NextcloudKit.shared.nkCommonInstance)
            .getRequestBodyFileListingTag(tagId: "162041106559733760", createProperties: nil)
        #expect(body.contains("<oc:filter-files"))
        #expect(body.contains("<oc:systemtag>162041106559733760</oc:systemtag>"))
        #expect(!body.contains("<oc:favorite>"))
    }
}
