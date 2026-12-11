// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Marino Faggiana
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing
@testable import NextcloudKit

struct PhotoFolderItemTests {
    @Test func readsTheListingOfCurrentServers() throws {
        // As answered by Nextcloud 36 for /apps/photos/api/v1/albums/Photos/Trip, shortened.
        let json = """
        [
          {"id": "15", "filename": "/Photos/Trip", "mtime": 1797010455, "mime": "httpd/unix-directory", "size": 1, "type": "dir",
           "permissions": "RGDNVCK", "owner": "admin", "attributes": {"etag": "a1", "hasPreview": false, "favorite": 0}},
          {"id": "16", "filename": "/Photos/Trip/Day2", "mtime": 1797010455, "mime": "httpd/unix-directory", "size": 1, "type": "dir",
           "permissions": "RGDNVCK", "owner": "admin", "attributes": {"etag": "b2", "hasPreview": false, "favorite": 0}},
          {"id": "20", "filename": "/Photos/Trip/beach 1.jpg", "mtime": 1797010455, "mime": "image/jpeg", "size": 1, "type": "file",
           "permissions": "RGDNVW", "owner": "admin", "attributes": {"etag": "c3", "hasPreview": true, "favorite": 1}}
        ]
        """
        let items = try #require(NKPhotoFolderItem.items(from: Data(json.utf8)))

        #expect(items.map(\.fileId) == ["15", "16", "20"])
        #expect(items.map(\.isFolder) == [true, true, false])
        #expect(items[1].name == "Day2")
        #expect(items[2].name == "beach 1.jpg")
        #expect(items[2].mimeType == "image/jpeg")
        #expect(items[2].etag == "c3")
    }

    @Test func readsTheListingOfOlderServers() throws {
        // Nextcloud 30 to 35 send the file id as a number and the etag at the top level.
        let json = """
        [
          {"basename": "", "etag": "r0", "fileid": 7, "filename": "/", "lastmod": 1, "mime": "httpd/unix-directory",
           "size": 1, "type": "dir", "permissions": "RGDNVCK", "hasPreview": false},
          {"basename": "Family", "etag": "f1", "fileid": 17, "filename": "/Family", "lastmod": 1, "mime": "httpd/unix-directory",
           "size": 1, "type": "dir", "permissions": "RGDNVCK", "hasPreview": false}
        ]
        """
        let items = try #require(NKPhotoFolderItem.items(from: Data(json.utf8)))

        #expect(items.map(\.fileId) == ["7", "17"])
        #expect(items[0].name.isEmpty)
        #expect(items[1].name == "Family")
        #expect(items[1].etag == "f1")
    }

    @Test func rejectsAnErrorResponse() {
        #expect(NKPhotoFolderItem.items(from: Data(#"{"message":"CSRF check failed"}"#.utf8)) == nil)
    }
}
