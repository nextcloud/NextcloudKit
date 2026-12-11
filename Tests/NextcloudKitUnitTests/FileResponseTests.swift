// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Claudio Cambra
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing
@testable import NextcloudKit

struct FileResponseTests {
    @Test
    func parsesStandardFileResponse() async throws {
        let files = await parse("""
        <d:multistatus xmlns:d="DAV:" xmlns:oc="http://owncloud.org/ns">
          <d:response>
            <d:href>/remote.php/dav/files/user/document.txt</d:href>
            <d:propstat>
              <d:prop>
                <oc:id>00000042instance</oc:id>
                <oc:fileid>42</oc:fileid>
                <d:getetag>"current-etag"</d:getetag>
              </d:prop>
              <d:status>HTTP/1.1 200 OK</d:status>
            </d:propstat>
            <d:propstat>
              <d:prop><oc:favorite/></d:prop>
              <d:status>HTTP/1.1 404 Not Found</d:status>
            </d:propstat>
          </d:response>
        </d:multistatus>
        """)

        #expect(files.count == 1)
        let file = try #require(files.first)
        #expect(file.fileName == "document.txt")
        #expect(file.ocId == "00000042instance")
        #expect(file.fileId == "42")
        #expect(file.etag == "current-etag")
    }

    @Test
    func readsPropertiesFromAllSuccessfulGroups() async throws {
        let files = await parse("""
        <d:multistatus xmlns:d="DAV:" xmlns:oc="http://owncloud.org/ns">
          <d:response>
            <d:href>/remote.php/dav/files/user/document.txt</d:href>
            <d:propstat>
              <d:prop>
                <d:getetag/>
                <oc:checksums><oc:checksum>MD5:unavailable</oc:checksum></oc:checksums>
              </d:prop>
              <d:status>HTTP/1.1 404 Not Found</d:status>
            </d:propstat>
            <d:propstat>
              <d:prop><d:getetag>"current-etag"</d:getetag></d:prop>
              <d:status>HTTP/1.1 200 OK</d:status>
            </d:propstat>
            <d:propstat>
              <d:prop>
                <oc:id>00000042instance</oc:id>
                <oc:checksums>
                  <oc:checksum>SHA1:abc123</oc:checksum>
                  <checksum xmlns="http://owncloud.org/ns">MD5:def456</checksum>
                </oc:checksums>
                <oc:data-fingerprint>restore-1</oc:data-fingerprint>
                <oc:downloadURL>https://example.invalid/download?a=1&amp;b=2</oc:downloadURL>
              </d:prop>
              <d:status>HTTP/1.1 200 OK</d:status>
            </d:propstat>
          </d:response>
        </d:multistatus>
        """)

        let file = try #require(files.first)
        #expect(file.ocId == "00000042instance")
        #expect(file.etag == "current-etag")
        #expect(file.checksums == "SHA1:abc123 MD5:def456")
        #expect(file.dataFingerprint == "restore-1")
        #expect(file.downloadURL == "https://example.invalid/download?a=1&b=2")
    }

    @Test
    func resolvesAlternateDefaultAndLocallyRedeclaredNamespaces() async throws {
        let files = await parse("""
        <dav:multistatus xmlns:dav="DAV:" xmlns:oc="urn:unrelated" xmlns:nc="http://nextcloud.org/ns">
          <response xmlns="DAV:">
            <href>/remote.php/dav/files/user/folder/</href>
            <propstat>
              <prop>
                <oc:id xmlns:oc="http://owncloud.org/ns">00000042instance</oc:id>
                <file:fileid xmlns:file="http://owncloud.org/ns">42</file:fileid>
                <resourcetype><collection/></resourcetype>
                <nc:metadata-photos-exif xmlns:exif="urn:exif">
                  <exif:Date>2026:11:16</exif:Date>
                </nc:metadata-photos-exif>
                <nc:system-tags>
                  <tag:system-tag xmlns:tag="http://nextcloud.org/ns"
                                  xmlns:file="http://owncloud.org/ns"
                                  file:id="7"
                                  tag:color="336699"
                                  oc:id="unrelated">Receipts</tag:system-tag>
                </nc:system-tags>
              </prop>
              <status>HTTP/1.1 200 OK</status>
            </propstat>
          </response>
        </dav:multistatus>
        """)

        let file = try #require(files.first)
        #expect(file.fileName == "folder")
        #expect(file.directory)
        #expect(file.ocId == "00000042instance")
        #expect(file.fileId == "42")
        #expect(file.exifPhotos == [["exif:Date": "2026:11:16"]])
        #expect(file.tags == [NKTag(id: "7", name: "Receipts", color: "#336699")])
    }

    @Test(arguments: ["", "<oc:id/>", "<unrelated:id>wrong-id</unrelated:id>"])
    func preservesMissingIDWithoutSubstitutingTheNumericFileID(_ property: String) async throws {
        let files = await parse("""
        <d:multistatus xmlns:d="DAV:" xmlns:oc="http://owncloud.org/ns" xmlns:unrelated="urn:unrelated">
          <d:response>
            <d:href>/remote.php/dav/files/user/document.txt</d:href>
            <d:propstat>
              <d:prop>
                \(property)
                <oc:fileid>42</oc:fileid>
              </d:prop>
              <d:status>HTTP/1.1 200 OK</d:status>
            </d:propstat>
            <d:propstat>
              <d:prop><oc:id>unavailable-id</oc:id></d:prop>
              <d:status>HTTP/1.1 404 Not Found</d:status>
            </d:propstat>
          </d:response>
        </d:multistatus>
        """)

        let file = try #require(files.first)
        #expect(file.ocId.isEmpty)
        #expect(file.fileId == "42")
    }

    @Test
    func rejectsIDFromAnUnrelatedNamespaceBoundToTheExpectedPrefix() async throws {
        let files = await parse("""
        <d:multistatus xmlns:d="DAV:" xmlns:oc="urn:unrelated">
          <d:response>
            <d:href>/remote.php/dav/files/user/document.txt</d:href>
            <d:propstat>
              <d:prop><oc:id>wrong-id</oc:id></d:prop>
              <d:status>HTTP/1.1 200 OK</d:status>
            </d:propstat>
          </d:response>
        </d:multistatus>
        """)

        let file = try #require(files.first)
        #expect(file.ocId.isEmpty)
    }

    @Test(arguments: ["", "/instance//nextcloud"])
    func readsTrashPropertiesFromSuccessfulGroupsWithAlternateNamespaces(webroot: String) async throws {
        let xml = """
        <multistatus xmlns="DAV:" xmlns:file="http://owncloud.org/ns" xmlns:trash="http://nextcloud.org/ns">
          <response>
            <href>\(webroot)/remote.php/dav/trashbin/user/trash/</href>
            <propstat>
              <prop><resourcetype><collection/></resourcetype></prop>
              <status>HTTP/1.1 200 OK</status>
            </propstat>
          </response>
          <response>
            <href>\(webroot)/remote.php/dav/trashbin/user/trash/document.txt.d1700000000</href>
            <propstat>
              <prop><file:id>unavailable-id</file:id></prop>
              <status>HTTP/1.1 404 Not Found</status>
            </propstat>
            <propstat>
              <prop><file:id>00000042instance</file:id></prop>
              <status>HTTP/1.1 200 OK</status>
            </propstat>
            <propstat>
              <prop>
                <file:fileid>42</file:fileid>
                <trash:trashbin-filename>document.txt</trash:trashbin-filename>
              </prop>
              <status>HTTP/1.1 200 OK</status>
            </propstat>
          </response>
        </multistatus>
        """
        let common = NKCommon()
        let files = await NKDataFileXML(nkCommonInstance: common).convertDataTrash(
            xmlData: Data(xml.utf8),
            nkSession: makeSession(common: common, urlBase: "https://example.invalid" + webroot),
            showHiddenFiles: true
        )

        #expect(files.count == 1)
        let file = try #require(files.first)
        #expect(file.ocId == "00000042instance")
        #expect(file.fileId == "42")
        #expect(file.trashbinFileName == "document.txt")
        #expect(file.filePath == "https://example.invalid\(webroot)/remote.php/dav/trashbin/user/trash/")
    }

    private func makeSession(common: NKCommon, urlBase: String = "https://example.invalid") -> NKSession {
        NKSession(
            nkCommonInstance: common,
            urlBase: urlBase,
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
    }

    private func parse(_ xml: String) async -> [NKFile] {
        let common = NKCommon()
        return await NKDataFileXML(nkCommonInstance: common).convertDataFile(
            xmlData: Data(xml.utf8),
            nkSession: makeSession(common: common),
            rootFileName: common.rootFileName,
            showHiddenFiles: true,
            includeHiddenFiles: [],
            requestURL: nil
        )
    }
}
