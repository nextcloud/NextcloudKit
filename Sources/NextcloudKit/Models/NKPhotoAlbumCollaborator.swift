// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Marino Faggiana
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Someone an album is shared with, as listed in its `nc:collaborators` property.
///
/// For an album the user owns, these are the users, groups and public links it is shared with.
/// For a shared album, the server lists only the owner, with the kind the album was received
/// through (`.user`, or `.group` when it was shared with one of the user's groups).
public struct NKPhotoAlbumCollaborator: Codable, Hashable, Sendable {
    /// The share types the Photos app supports, with the server's raw values.
    public enum Kind: Int, Codable, Sendable {
        case user = 0
        case group = 1
        case link = 3
    }

    /// The user ID, the group ID, or the public link token.
    public let id: String
    /// The display name.
    public let label: String
    public let kind: Kind

    public init(id: String, label: String, kind: Kind) {
        self.id = id
        self.label = label
        self.kind = kind
    }

    /// A public link to create. The server generates its token when the collaborators are saved.
    public static func newPublicLink(label: String = "") -> NKPhotoAlbumCollaborator {
        NKPhotoAlbumCollaborator(id: "", label: label, kind: .link)
    }
}
