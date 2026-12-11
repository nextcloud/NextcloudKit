// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Marino Faggiana
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import SwiftyJSON

/// A folder or a photo or video of the Folders view of the Photos app.
///
/// The server lists only the folders that hold photos or videos, up to four levels down,
/// and skips folders with a `.nomedia` or `.noimage` file.
public struct NKPhotoFolderItem: Hashable, Sendable {
    /// The file id.
    public let fileId: String
    /// The path relative to the account's root, starting with `/`, for example `/Photos/Trip`.
    public let path: String
    public let mimeType: String
    public let isFolder: Bool
    public let etag: String?

    /// The last path component; empty for the root.
    public var name: String {
        (path as NSString).lastPathComponent == "/" ? "" : (path as NSString).lastPathComponent
    }

    public init(fileId: String, path: String, mimeType: String, isFolder: Bool, etag: String? = nil) {
        self.fileId = fileId
        self.path = path
        self.mimeType = mimeType
        self.isFolder = isFolder
        self.etag = etag
    }

    /// Reads a listing of `apps/photos/api/v1/albums/<path>`. Servers up to Nextcloud 35 send
    /// `fileid` as a number and the etag at the top level; later ones send `id` as a string
    /// and the etag under `attributes`.
    static func items(from data: Data) -> [NKPhotoFolderItem]? {
        guard let json = try? JSON(data: data), let entries = json.array else { return nil }
        return entries.compactMap { entry in
            let fileId = entry["id"].string ?? entry["fileid"].int.map(String.init) ?? entry["fileid"].string
            guard let fileId, let path = entry["filename"].string else { return nil }
            return NKPhotoFolderItem(fileId: fileId,
                                     path: path,
                                     mimeType: entry["mime"].stringValue,
                                     isFolder: entry["type"].string == "dir",
                                     etag: entry["attributes"]["etag"].string ?? entry["etag"].string)
        }
    }
}
