// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Marino Faggiana
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing
@testable import NextcloudKit

struct AlbumCollaboratorsTests {
    private let collectionURL = URL(string: "https://example.com/remote.php/dav/photos/bob/sharedalbums/")!

    private func multistatus(_ href: String, _ prop: String) -> Data {
        Data("""
        <d:multistatus xmlns:d="DAV:" xmlns:nc="http://nextcloud.org/ns">
          <d:response>
            <d:href>\(href)</d:href>
            <d:propstat><d:prop>\(prop)</d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat>
          </d:response>
        </d:multistatus>
        """.utf8)
    }

    @Test func parsesCollaboratorsAndSkipsUnknownKinds() {
        let data = multistatus("/remote.php/dav/photos/alice/albums/Holiday/", """
        <nc:collaborators>
          <nc:collaborator><id>bob</id><label>Bob B.</label><type>0</type></nc:collaborator>
          <nc:collaborator><id>family</id><label>family</label><type>1</type></nc:collaborator>
          <nc:collaborator><id>fyC5PfVBcvSvH9IQ</id><label>Public link</label><type>3</type></nc:collaborator>
          <nc:collaborator><id>x@example.com</id><label>x</label><type>4</type></nc:collaborator>
        </nc:collaborators>
        <nc:original-name>Holiday</nc:original-name>
        """)
        let album = NextcloudKit.shared.parseAlbumsXML(account: "alice", data: data, collectionURL: collectionURL).first
        #expect(album?.collaboratorList == [
            NKPhotoAlbumCollaborator(id: "bob", label: "Bob B.", kind: .user),
            NKPhotoAlbumCollaborator(id: "family", label: "family", kind: .group),
            NKPhotoAlbumCollaborator(id: "fyC5PfVBcvSvH9IQ", label: "Public link", kind: .link)
        ])
        #expect(album?.originalName == "Holiday")
        #expect(album?.isShared == false)
        #expect(album?.displayName == "Holiday")
    }

    @Test func sharedAlbumNameLeavesOutTheOwner() {
        let data = multistatus("/remote.php/dav/photos/bob/sharedalbums/Holiday%20%232%20(alice)/", """
        <nc:collaborators>
          <nc:collaborator><id>alice</id><label>Alice A.</label><type>1</type></nc:collaborator>
        </nc:collaborators>
        """)
        let album = NextcloudKit.shared.parseAlbumsXML(account: "bob", data: data, collectionURL: collectionURL).first
        #expect(album?.isShared == true)
        #expect(album?.name == "Holiday #2 (alice)")
        #expect(album?.displayName == "Holiday #2")
        #expect(album?.collaboratorList.first?.kind == .group)
        #expect(album?.collection == .sharedAlbums)
    }

    @Test func placeIsReadFromItsPath() {
        // As the server sends it: the properties a place lacks come in a second propstat with status 404.
        let data = Data("""
        <d:multistatus xmlns:d="DAV:" xmlns:nc="http://nextcloud.org/ns">
          <d:response>
            <d:href>/remote.php/dav/photos/bob/places/Vatican%20City/</d:href>
            <d:propstat><d:prop><nc:last-photo>67</nc:last-photo><nc:nbItems>3</nc:nbItems></d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat>
            <d:propstat><d:prop><nc:location/><nc:dateRange/><nc:collaborators/></d:prop><d:status>HTTP/1.1 404 Not Found</d:status></d:propstat>
          </d:response>
        </d:multistatus>
        """.utf8)
        let url = URL(string: "https://example.com/remote.php/dav/photos/bob/places/")!
        let place = NextcloudKit.shared.parseAlbumsXML(account: "bob", data: data, collectionURL: url).first
        #expect(place?.collection == .places)
        #expect(place?.isShared == false)
        #expect(place?.name == "Vatican City")
        #expect(place?.displayName == "Vatican City")
        #expect(place?.itemCount == 3)
        #expect(place?.lastPhotoId == "67")
        #expect(NKPhotoAlbum(account: "bob", href: "/albums/Trip/").collection == .albums)
    }

    @Test func collaboratorsRoundTripThroughCodable() throws {
        let list = [NKPhotoAlbumCollaborator(id: "family", label: "Family", kind: .group), .newPublicLink()]
        let decoded = try JSONDecoder().decode([NKPhotoAlbumCollaborator].self, from: JSONEncoder().encode(list))
        #expect(decoded == list)
    }

    @Test func sharedAlbumNameWithoutTheOwnerSuffixStaysWhole() {
        let album = NKPhotoAlbum(account: "bob",
                                 href: "/remote.php/dav/photos/bob/sharedalbums/(alice)/",
                                 collaboratorList: [NKPhotoAlbumCollaborator(id: "alice", label: "alice", kind: .user)])
        #expect(album.displayName == "(alice)")
        #expect(NKPhotoAlbum(account: "bob", href: "/remote.php/dav/photos/bob/sharedalbums/Trip (alice)/").displayName == "Trip (alice)")
    }

    @Test func endpointUsesTheCollection() {
        let kit = NextcloudKit.shared
        #expect(kit.albumEndpoint(userId: "bob") == "remote.php/dav/photos/bob/albums/")
        #expect(kit.albumEndpoint(userId: "bob", collection: .sharedAlbums, albumName: "Trip (alice)", fileName: "22-a.jpg")
                == "remote.php/dav/photos/bob/sharedalbums/Trip%20%28alice%29/22-a.jpg")
    }

    @Test func requestBodyEncodesCollaboratorsAsEscapedJSON() throws {
        let body = try #require(NextcloudKit.shared.albumCollaboratorsRequestBody([
            NKPhotoAlbumCollaborator(id: "bob", label: "Bob <&>", kind: .user),
            .newPublicLink()
        ]))
        let start = try #require(body.range(of: "<nc:collaborators>"))
        let end = try #require(body.range(of: "</nc:collaborators>"))
        let json = String(body[start.upperBound..<end.lowerBound])
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&amp;", with: "&")
        let entries = try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [[String: Any]])
        #expect(entries.count == 2)
        #expect(entries[0]["id"] as? String == "bob")
        #expect(entries[0]["label"] as? String == "Bob <&>")
        #expect(entries[0]["type"] as? Int == 0)
        #expect(entries[1]["id"] as? String == "")
        #expect(entries[1]["type"] as? Int == 3)
        #expect(!body.contains("Bob <&>"))
    }
}
